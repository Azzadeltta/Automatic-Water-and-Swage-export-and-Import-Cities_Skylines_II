using System.Collections.Generic;
using Colossal.Serialization.Entities;
using Game;
using Game.Buildings;
using Game.Common;
using Game.Net;
using Game.Simulation;
using Game.Tools;
using Unity.Collections;
using Unity.Entities;

namespace AutomaticWaterExport
{
    /// <summary>
    /// Gives the city virtual outside water/sewage connections, so the game's own simulation
    /// exports (and imports) fresh water and sewage as if real ones had been built.
    /// </summary>
    /// <remarks>
    /// A real outside connection in vanilla (game 1.7.0f1,
    /// WaterPipeOutsideConnectionGraphSystem.CreateOutsideConnectionsJob) is only:
    ///
    ///   node = netNode.WaterPipeNodeConnection.m_WaterPipeNode   // an ordinary pipe node
    ///   AddComponent&lt;TradeNode&gt;(node)
    ///   CreateFlowEdge(sourceNode -> node, 0, 0)
    ///   CreateFlowEdge(node -> sinkNode, 0, 0)
    ///
    /// The flow solver gives trade edges 2^30-1 capacity (WaterPipeFlowSystem.FlowPhase), and
    /// WaterTradeSystem bills their flow. Two kinds of node get this treatment:
    ///
    ///   1. Building connections: the pipe node of every pumping station and sewage outlet.
    ///      Its output is exported right where it is produced, so no pipe between the building
    ///      and the connection limits it, whatever its capacity. A building's own pipe stub
    ///      only carries what the building handles (fresh water for a pump, sewage for an
    ///      outlet), so these cannot do the rest.
    ///
    ///   2. Network connections: every pipe network without a connection that both fresh water
    ///      and sewage reach (a real one, or one made here) gets a new trade node, joined to its
    ///      biggest ordinary pipe by a link that never limits it. Through it the network imports
    ///      water when short and exports its sewage, even with no pump or outlet of its own.
    ///
    /// Separate networks stay separate: networks are found by walking pipe edges only, never
    /// through the global source/sink, and the only edges added go to the source and sink
    /// (the ends of the flow) or between a network and its own new node, never a path between
    /// two networks.
    ///
    /// TradeNode and the edges are saved with the city. Nodes that already have TradeNode are
    /// skipped, so nothing is duplicated after a load. If the tagged pipe or building is
    /// removed the game deletes the node with its edges, and the next scan replaces it.
    /// </remarks>
    public partial class VirtualOutsideConnectionSystem : GameSystemBase
    {
        /// <summary>
        /// Frames to wait after the last pipe/building change before scanning, so the game's
        /// graph systems (Modification1..5 and their barriers) have finished rebuilding the
        /// pipe graph. Also batches a drag of many pipe segments into one scan.
        /// </summary>
        private const int kSettleFrames = 32;

        /// <summary>
        /// Frames between routine scans (~17 s at 60 fps, game speed 1). Catches changes that no
        /// pipe edit announces: a pump or homes joining a network through their road
        /// connection, the first water user moving into an empty network.
        /// </summary>
        private const int kPeriodicFrames = 1024;

        private WaterPipeFlowSystem m_WaterPipeFlowSystem;
        private ModificationBarrier3 m_ModificationBarrier;
        private EntityQuery m_WaterBuildingQuery;
        private EntityQuery m_PipeNodeQuery;
        private EntityQuery m_ChangeQuery;
        private EntityQuery m_RealConnectionQuery;
        private EntityQuery m_TradeNodeQuery;

        /// <summary>Frames left until the next scan.</summary>
        private int m_FramesUntilScan = kPeriodicFrames;
        private readonly System.Diagnostics.Stopwatch m_Stopwatch = new System.Diagnostics.Stopwatch();

        private BufferLookup<ConnectedFlowEdge> m_ConnectedEdges;
        private ComponentLookup<WaterPipeEdge> m_Edges;
        private ComponentLookup<TradeNode> m_TradeNodes;

        // Reused between scans to avoid allocating every time.
        private readonly HashSet<Entity> m_Visited = new HashSet<Entity>();
        private readonly HashSet<Entity> m_TaggedThisScan = new HashSet<Entity>();
        private readonly Queue<Entity> m_Open = new Queue<Entity>();

        private EntityCommandBuffer m_CommandBuffer;
        private bool m_HasCommandBuffer;

        protected override void OnCreate()
        {
            base.OnCreate();
            m_WaterPipeFlowSystem = World.GetOrCreateSystemManaged<WaterPipeFlowSystem>();
            m_ModificationBarrier = World.GetOrCreateSystemManaged<ModificationBarrier3>();

            m_WaterBuildingQuery = GetEntityQuery(new EntityQueryDesc
            {
                All = new[] { ComponentType.ReadOnly<Building>(), ComponentType.ReadOnly<Game.Net.SubNet>() },
                Any = new[] { ComponentType.ReadOnly<WaterPumpingStation>(), ComponentType.ReadOnly<SewageOutlet>() },
                None = new[] { ComponentType.ReadOnly<Temp>(), ComponentType.ReadOnly<Deleted>() },
            });

            m_PipeNodeQuery = GetEntityQuery(
                ComponentType.ReadOnly<WaterPipeNode>(),
                ComponentType.ReadOnly<ConnectedFlowEdge>(),
                ComponentType.Exclude<Deleted>());
            // Anything that can change the pipe graph: pipes/roads with pipes, and the water
            // buildings handled here, being created, updated or deleted. The game sets these
            // tags for a single frame, so this query is empty (and free to check) while the
            // city is not being edited.
            var changeDescs = new List<EntityQueryDesc>();
            foreach (ComponentType tag in new[] { ComponentType.ReadOnly<Created>(), ComponentType.ReadOnly<Updated>(), ComponentType.ReadOnly<Deleted>() })
            {
                foreach (ComponentType kind in new[] { ComponentType.ReadOnly<Game.Net.WaterPipeConnection>(), ComponentType.ReadOnly<WaterPumpingStation>(), ComponentType.ReadOnly<SewageOutlet>() })
                {
                    changeDescs.Add(new EntityQueryDesc { All = new[] { tag, kind }, None = new[] { ComponentType.ReadOnly<Temp>() } });
                }
            }
            m_ChangeQuery = GetEntityQuery(changeDescs.ToArray());

            m_RealConnectionQuery = GetEntityQuery(
                ComponentType.ReadOnly<Game.Objects.WaterPipeOutsideConnection>(),
                ComponentType.ReadOnly<Owner>(),
                ComponentType.Exclude<Deleted>(),
                ComponentType.Exclude<Temp>());
            m_TradeNodeQuery = GetEntityQuery(
                ComponentType.ReadOnly<TradeNode>(),
                ComponentType.ReadOnly<WaterPipeNode>(),
                ComponentType.ReadOnly<ConnectedFlowEdge>(),
                ComponentType.Exclude<Deleted>());

            m_ConnectedEdges = GetBufferLookup<ConnectedFlowEdge>(true);
            m_Edges = GetComponentLookup<WaterPipeEdge>(true);
            m_TradeNodes = GetComponentLookup<TradeNode>(true);
        }

        protected override void OnGameLoadingComplete(Purpose purpose, GameMode mode)
        {
            base.OnGameLoadingComplete(purpose, mode);
            // One scan after every load: connects existing cities and replaces anything lost.
            m_FramesUntilScan = kSettleFrames;
            // A city saved while the mod was on still has its connections: strip them if it is off now.
            m_RemovalPending = !IsEnabled;
        }

        private static bool IsEnabled => Mod.Settings?.Enabled ?? true;

        /// <summary>Enabled value the city's connections currently reflect.</summary>
        private bool m_AppliedEnabled = true;
        private bool m_RemovalPending;

        protected override void OnUpdate()
        {
            bool enabled = IsEnabled;
            if (Setting.RefreshRequested || enabled != m_AppliedEnabled)
            {
                Setting.RefreshRequested = false;
                m_AppliedEnabled = enabled;
                m_RemovalPending = true;
            }

            if (m_RemovalPending && m_WaterPipeFlowSystem.sourceNode != Entity.Null)
            {
                m_RemovalPending = false;
                RemoveOwnConnections();
                // Scan again once the game has cleaned up the deleted edges (if still enabled).
                m_FramesUntilScan = kSettleFrames;
                return;
            }

            if (!enabled)
                return;

            // Restart the countdown on every change, so a long edit ends in a single scan.
            if (!m_ChangeQuery.IsEmptyIgnoreFilter)
                m_FramesUntilScan = kSettleFrames;

            if (--m_FramesUntilScan > 0)
                return;
            m_FramesUntilScan = kPeriodicFrames;

            Entity source = m_WaterPipeFlowSystem.sourceNode;
            Entity sink = m_WaterPipeFlowSystem.sinkNode;
            if (source == Entity.Null || sink == Entity.Null)
            {
                m_FramesUntilScan = kSettleFrames; // graph not ready yet, try again shortly
                return;
            }

            m_Stopwatch.Restart();

            // Main-thread reads of graph data the flow jobs may be using.
            CompleteDependency();
            m_ConnectedEdges.Update(this);
            m_Edges.Update(this);
            m_TradeNodes.Update(this);

            m_HasCommandBuffer = false;
            m_TaggedThisScan.Clear();

            int buildings = ConnectWaterBuildings(source, sink);
            int networks = ConnectPipeNetworks(source, sink);

            m_Stopwatch.Stop();
            // Quiet when nothing changed; always report a slow scan.
            double ms = m_Stopwatch.Elapsed.TotalMilliseconds;
            if (buildings > 0 || networks > 0 || ms > 5.0)
                Mod.Log.Info($"Scan took {ms:0.00} ms; connected to the outside: {buildings} water building(s), {networks} pipe network(s)");
        }

        // ---------- 1. building connections ----------

        private int ConnectWaterBuildings(Entity source, Entity sink)
        {
            int added = 0;
            NativeArray<Entity> buildings = m_WaterBuildingQuery.ToEntityArray(Allocator.Temp);
            try
            {
                for (int i = 0; i < buildings.Length; i++)
                {
                    if (TryGetBuildingPipeNode(buildings[i], out Entity node) && !m_TradeNodes.HasComponent(node))
                    {
                        Connect(node, source, sink);
                        added++;
                    }
                }
            }
            finally
            {
                buildings.Dispose();
            }
            return added;
        }

        /// <summary>The pipe node of the building's own net node, the kind a real connection uses.</summary>
        private bool TryGetBuildingPipeNode(Entity building, out Entity pipeNode)
        {
            DynamicBuffer<Game.Net.SubNet> subNets = EntityManager.GetBuffer<Game.Net.SubNet>(building, true);
            for (int i = 0; i < subNets.Length; i++)
            {
                Entity netNode = subNets[i].m_SubNet;
                if (!EntityManager.HasComponent<Node>(netNode) ||
                    !EntityManager.HasComponent<WaterPipeNodeConnection>(netNode))
                {
                    continue;
                }

                pipeNode = EntityManager.GetComponentData<WaterPipeNodeConnection>(netNode).m_WaterPipeNode;
                if (pipeNode != Entity.Null && m_ConnectedEdges.HasBuffer(pipeNode) &&
                    !EntityManager.HasComponent<Deleted>(pipeNode))
                {
                    return true;
                }
            }

            pipeNode = Entity.Null;
            return false;
        }

        // ---------- 2. network connections ----------

        /// <summary>
        /// Fresh and sewage capacity of the pipe joining a network to its connection node. Same
        /// as the solver's own trade capacity (2^30 - 1), so it never limits trade.
        /// </summary>
        private const int kLinkCapacity = 1073741823;

        private readonly List<Entity> m_OrphanedConnections = new List<Entity>();

        private int ConnectPipeNetworks(Entity source, Entity sink)
        {
            m_Visited.Clear();
            m_Visited.Add(source);
            m_Visited.Add(sink);
            m_OrphanedConnections.Clear();

            int added = 0;
            NativeArray<Entity> nodes = m_PipeNodeQuery.ToEntityArray(Allocator.Temp);
            try
            {
                for (int i = 0; i < nodes.Length; i++)
                {
                    if (m_Visited.Contains(nodes[i]))
                        continue;

                    ScanNetwork(nodes[i], source, sink, out bool hasFullConnection, out bool isServed, out Entity anchor);
                    if (!hasFullConnection && isServed && anchor != Entity.Null)
                    {
                        ConnectNetwork(anchor, source, sink);
                        added++;
                    }
                }
            }
            finally
            {
                nodes.Dispose();
            }

            // Connection nodes whose pipe was bulldozed: the game deleted the pipe node and the
            // link with it, leaving our node with only its source/sink edges. Remove it; the
            // network gets a new one on the next scan if it still exists.
            foreach (Entity orphan in m_OrphanedConnections)
                WaterPipeGraphUtils.DeleteFlowNode(EntityManager, orphan);
            if (m_OrphanedConnections.Count > 0)
                Mod.Log.Info($"Removed {m_OrphanedConnections.Count} unused network connection(s)");

            return added;
        }

        /// <summary>
        /// Walks one pipe network from <paramref name="start"/> without passing through the
        /// global source or sink.
        /// </summary>
        /// <param name="hasFullConnection">The network already has an outside connection that
        /// both fresh water and sewage reach (a real one, or one made here). A pump's or an
        /// outlet's does not count: its pipe carries only one of the two.</param>
        /// <param name="isServed">Some node has an edge to the source or sink: the network has a
        /// producer or consumer, so a connection would do something.</param>
        /// <param name="anchor">The ordinary pipe node (carries both, no direct source/sink
        /// edge of its own) with the most pipe capacity.</param>
        private void ScanNetwork(Entity start, Entity source, Entity sink,
            out bool hasFullConnection, out bool isServed, out Entity anchor)
        {
            hasFullConnection = false;
            isServed = false;
            anchor = Entity.Null;
            long bestCapacity = 0;

            m_Open.Clear();
            m_Open.Enqueue(start);
            m_Visited.Add(start);

            while (m_Open.Count > 0)
            {
                Entity node = m_Open.Dequeue();
                if (!m_ConnectedEdges.TryGetBuffer(node, out DynamicBuffer<ConnectedFlowEdge> connected))
                    continue;

                bool touchesSourceOrSink = false;
                int pipeEdges = 0;
                long freshCapacity = 0;
                long sewageCapacity = 0;

                for (int i = 0; i < connected.Length; i++)
                {
                    if (!m_Edges.TryGetComponent(connected[i].m_Edge, out WaterPipeEdge edge))
                        continue;

                    Entity other = edge.m_Start == node ? edge.m_End : edge.m_Start;
                    if (other == source || other == sink)
                    {
                        touchesSourceOrSink = true;
                        continue;
                    }

                    pipeEdges++;
                    freshCapacity += edge.m_FreshCapacity;
                    sewageCapacity += edge.m_SewageCapacity;

                    if (m_Visited.Add(other))
                        m_Open.Enqueue(other);
                }

                bool carriesBoth = freshCapacity > 0 && sewageCapacity > 0;
                bool isTrade = m_TradeNodes.HasComponent(node) || m_TaggedThisScan.Contains(node);

                if (isTrade)
                {
                    if (carriesBoth)
                        hasFullConnection = true;
                    else if (pipeEdges == 0 && !m_TaggedThisScan.Contains(node))
                        m_OrphanedConnections.Add(node);
                }
                else if (touchesSourceOrSink)
                {
                    // A producer or consumer hangs off this node: the network is in use.
                    // Not a candidate itself, it already has a source/sink edge.
                    isServed = true;
                }
                else if (carriesBoth)
                {
                    long capacity = System.Math.Min(freshCapacity, sewageCapacity);
                    if (capacity > bestCapacity)
                    {
                        bestCapacity = capacity;
                        anchor = node;
                    }
                }
            }
        }

        /// <summary>
        /// A new outside-connection node joined to <paramref name="anchor"/> by a pipe that
        /// never limits it:
        ///
        ///   anchor &lt;--(fresh max, sewage max)--&gt; node = TradeNode, source -> node -> sink
        ///
        /// The network trades through it exactly as through a real connection: water comes in
        /// when it is short, sewage goes out, billed by the game. The anchor itself is left
        /// untouched, so nothing in the game looks up edges it does not expect.
        /// </summary>
        private void ConnectNetwork(Entity anchor, Entity source, Entity sink)
        {
            EnsureCommandBuffer();
            EntityArchetype edgeArchetype = m_WaterPipeFlowSystem.edgeArchetype;

            Entity node = m_CommandBuffer.CreateEntity(m_WaterPipeFlowSystem.nodeArchetype);
            m_CommandBuffer.AddComponent<TradeNode>(node);
            WaterPipeGraphUtils.CreateFlowEdge(m_CommandBuffer, edgeArchetype, source, node, 0, 0);
            WaterPipeGraphUtils.CreateFlowEdge(m_CommandBuffer, edgeArchetype, node, sink, 0, 0);

            // Both directions, so it works whichever way the solver runs its edges.
            WaterPipeGraphUtils.CreateFlowEdge(m_CommandBuffer, edgeArchetype, anchor, node, kLinkCapacity, kLinkCapacity);
            WaterPipeGraphUtils.CreateFlowEdge(m_CommandBuffer, edgeArchetype, node, anchor, kLinkCapacity, kLinkCapacity);
        }

        // ---------- removal (toggle off, refresh) ----------

        /// <summary>
        /// Removes every outside connection that is not a real one, built in the game:
        /// connection nodes made here are deleted with their edges; tagged pipe nodes lose
        /// TradeNode and their source/sink edges. Also cleans up connections left by earlier
        /// test builds.
        /// </summary>
        private void RemoveOwnConnections()
        {
            CompleteDependency();
            Entity source = m_WaterPipeFlowSystem.sourceNode;
            Entity sink = m_WaterPipeFlowSystem.sinkNode;

            // Pipe nodes of real outside connections, found the way vanilla links them.
            var realNodes = new HashSet<Entity>();
            NativeArray<Entity> outside = m_RealConnectionQuery.ToEntityArray(Allocator.Temp);
            for (int i = 0; i < outside.Length; i++)
            {
                Entity owner = EntityManager.GetComponentData<Owner>(outside[i]).m_Owner;
                if (EntityManager.HasComponent<WaterPipeNodeConnection>(owner))
                    realNodes.Add(EntityManager.GetComponentData<WaterPipeNodeConnection>(owner).m_WaterPipeNode);
            }
            outside.Dispose();

            var deleteNodes = new List<Entity>();
            var untagNodes = new List<Entity>();
            var deleteEdges = new List<Entity>();

            NativeArray<Entity> tradeNodes = m_TradeNodeQuery.ToEntityArray(Allocator.Temp);
            for (int i = 0; i < tradeNodes.Length; i++)
            {
                Entity node = tradeNodes[i];
                if (realNodes.Contains(node))
                    continue;

                DynamicBuffer<ConnectedFlowEdge> connected = EntityManager.GetBuffer<ConnectedFlowEdge>(node, true);
                bool ownNetworkNode = true;
                var tradeEdges = new List<Entity>();
                for (int e = 0; e < connected.Length; e++)
                {
                    Entity edgeEntity = connected[e].m_Edge;
                    if (!EntityManager.HasComponent<WaterPipeEdge>(edgeEntity))
                        continue;
                    WaterPipeEdge edge = EntityManager.GetComponentData<WaterPipeEdge>(edgeEntity);
                    Entity other = edge.m_Start == node ? edge.m_End : edge.m_Start;
                    if (other == source || other == sink)
                        tradeEdges.Add(edgeEntity);
                    else if ((edge.m_FreshCapacity != 0 && edge.m_FreshCapacity != kLinkCapacity) || edge.m_SewageCapacity != kLinkCapacity)
                        ownNetworkNode = false;
                }

                if (ownNetworkNode)
                {
                    deleteNodes.Add(node);
                }
                else
                {
                    untagNodes.Add(node);
                    deleteEdges.AddRange(tradeEdges);
                }
            }
            tradeNodes.Dispose();

            // Structural changes only after all reads.
            foreach (Entity node in deleteNodes)
                WaterPipeGraphUtils.DeleteFlowNode(EntityManager, node);
            foreach (Entity edge in deleteEdges)
                EntityManager.AddComponent<Deleted>(edge); // vanilla removes deleted edges from their nodes
            foreach (Entity node in untagNodes)
                EntityManager.RemoveComponent<TradeNode>(node);

            Mod.Log.Info($"Removed {deleteNodes.Count + untagNodes.Count} automatic connection(s)");
        }

        // ---------- shared ----------

        private void EnsureCommandBuffer()
        {
            if (!m_HasCommandBuffer)
            {
                m_CommandBuffer = m_ModificationBarrier.CreateCommandBuffer();
                m_HasCommandBuffer = true;
            }
        }

        /// <summary>Same three steps as vanilla's CreateOutsideConnectionsJob.</summary>
        private void Connect(Entity node, Entity source, Entity sink)
        {
            EnsureCommandBuffer();
            m_CommandBuffer.AddComponent<TradeNode>(node);
            WaterPipeGraphUtils.CreateFlowEdge(m_CommandBuffer, m_WaterPipeFlowSystem.edgeArchetype, source, node, 0, 0);
            WaterPipeGraphUtils.CreateFlowEdge(m_CommandBuffer, m_WaterPipeFlowSystem.edgeArchetype, node, sink, 0, 0);
            m_TaggedThisScan.Add(node);
        }
    }
}
