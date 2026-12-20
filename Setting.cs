using System.Collections.Generic;
using Colossal;
using Colossal.IO.AssetDatabase;
using Game.Modding;
using Game.Settings;

namespace AutomaticWaterExport
{
    /// <summary>The mod's page in Options. Saved to ModsSettings/AutomaticWaterExport.</summary>
    [FileLocation("ModsSettings/" + Mod.Name + "/" + Mod.Name)]
    public class Setting : ModSetting
    {
        public const string kSection = "Main";

        public Setting(IMod mod) : base(mod)
        {
        }

        /// <summary>
        /// Off: every connection the mod made is removed and no new ones are made. Real outside
        /// connections are never touched.
        /// </summary>
        [SettingsUISection(kSection)]
        public bool Enabled { get; set; } = true;

        /// <summary>Set by the button; the system consumes it on its next update.</summary>
        public static bool RefreshRequested { get; set; }

        /// <summary>Removes every connection the mod made and makes them again from scratch.</summary>
        [SettingsUISection(kSection)]
        [SettingsUIButton]
        [SettingsUIConfirmation]
        public bool RefreshConnections
        {
            set { RefreshRequested = true; }
        }

        public override void SetDefaults()
        {
            Enabled = true;
        }
    }

    /// <summary>English text for the options page.</summary>
    public class LocaleEN : IDictionarySource
    {
        private readonly Setting m_Setting;

        public LocaleEN(Setting setting)
        {
            m_Setting = setting;
        }

        public IEnumerable<KeyValuePair<string, string>> ReadEntries(IList<IDictionaryEntryError> errors, Dictionary<string, int> indexCounts)
        {
            return new Dictionary<string, string>
            {
                { m_Setting.GetSettingsLocaleID(), "Automatic Sewage and Water Export" },
                { m_Setting.GetOptionTabLocaleID(Setting.kSection), "Main" },

                { m_Setting.GetOptionLabelLocaleID(nameof(Setting.Enabled)), "Enable automatic export" },
                { m_Setting.GetOptionDescLocaleID(nameof(Setting.Enabled)),
                    "Trade water and sewage with neighbouring cities without an outside pipe connection. " +
                    "Turn off to remove every connection this mod made; real outside connections are not affected." },

                { m_Setting.GetOptionLabelLocaleID(nameof(Setting.RefreshConnections)), "Refresh connections" },
                { m_Setting.GetOptionDescLocaleID(nameof(Setting.RefreshConnections)),
                    "Remove every connection this mod made and make them again. Use it if a network stops exporting." },
                { m_Setting.GetOptionWarningLocaleID(nameof(Setting.RefreshConnections)),
                    "Rebuild all automatic water and sewage connections now?" },
            };
        }

        public void Unload()
        {
        }
    }
}
