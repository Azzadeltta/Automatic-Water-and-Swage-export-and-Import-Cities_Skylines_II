using Colossal.IO.AssetDatabase;
using Colossal.Logging;
using Game;
using Game.Modding;
using Game.SceneFlow;

namespace AutomaticWaterExport
{
    /// <summary>
    /// Entry point. The game finds this class by scanning the assembly for IMod.
    /// </summary>
    /// <remarks>
    /// The game creates this object with FormatterServices.GetUninitializedObject, so the
    /// constructor and instance field initializers never run. Keep state in statics or
    /// assign it inside OnLoad.
    /// </remarks>
    public class Mod : IMod
    {
        public const string Name = "AutomaticWaterExport";

        /// <summary>Writes to Logs/AutomaticWaterExport.log in the game's user data folder.</summary>
        public static readonly ILog Log = LogManager.GetLogger(Name).SetShowsErrorsInUI(false);

        public void OnLoad(UpdateSystem updateSystem)
        {
            Log.Info($"{Name} loading");

            Settings = new Setting(this);
            Settings.RegisterInOptionsUI();
            GameManager.instance.localizationManager.AddSource("en-US", new LocaleEN(Settings));
            AssetDatabase.global.LoadSettings(Name, Settings, new Setting(this));

            // Same phase as vanilla's WaterPipeOutsideConnectionGraphSystem, whose barrier
            // (ModificationBarrier3) is also used for the graph changes.
            updateSystem.UpdateAt<VirtualOutsideConnectionSystem>(SystemUpdatePhase.Modification3);
        }

        /// <summary>The options page. Null before OnLoad and after OnDispose.</summary>
        public static Setting Settings { get; private set; }

        public void OnDispose()
        {
            Log.Info($"{Name} disposed");
            Settings?.UnregisterInOptionsUI();
            Settings = null;
        }
    }
}
