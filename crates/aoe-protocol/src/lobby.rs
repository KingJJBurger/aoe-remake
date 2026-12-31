use serde::{Deserialize, Serialize};

/// Original AoE 1 (1997 / Rise of Rome) map sizes plus an extra-large 8-player arena.
#[derive(
    Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Hash, Default, Serialize, Deserialize,
)]
pub enum MapSize {
    /// Original Tiny (72x72)
    Tiny,
    /// Original Small (96x96)
    Small,
    /// Original Medium (120x120)
    #[default]
    Medium,
    /// Original Large (144x144)
    Large,
    /// Original Huge (200x200)
    Huge,
    /// Original Gigantic (240x240)
    Gigantic,
    /// Extra-Large 8-Player Arena (256x256) for spacious 8-player multiplayer matches
    XlArena,
}

impl MapSize {
    /// Returns map width and height in isometric tiles.
    #[must_use]
    pub const fn dimensions(self) -> (u16, u16) {
        match self {
            Self::Tiny => (72, 72),
            Self::Small => (96, 96),
            Self::Medium => (120, 120),
            Self::Large => (144, 144),
            Self::Huge => (200, 200),
            Self::Gigantic => (240, 240),
            Self::XlArena => (256, 256),
        }
    }

    /// Human-readable label for UI & stats.
    #[must_use]
    pub const fn label(self) -> &'static str {
        match self {
            Self::Tiny => "Winzig (72x72)",
            Self::Small => "Klein (96x96)",
            Self::Medium => "Mittel (120x120)",
            Self::Large => "Groß (144x144)",
            Self::Huge => "Riesig (200x200)",
            Self::Gigantic => "Gigantisch (240x240)",
            Self::XlArena => "XL 8-Spieler Arena (256x256)",
        }
    }
}

/// Classic AoE 1 (1997 / Rise of Rome) Random Map terrain layouts.
#[derive(
    Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Hash, Default, Serialize, Deserialize,
)]
#[repr(u8)]
pub enum MapType {
    /// Classic rolling highlands with organic valley lakes & forests (default).
    #[default]
    Highland = 0,
    /// Original AoE 1 "Binnenland": expansive land-dominated terrain with small lakes & dense woods.
    Inland = 1,
    /// Natural angled coastline with bays, headlands & fish-rich open sea.
    Coastal = 2,
    /// Asymmetric super-continent ringed by navigable ocean and outer islets.
    Continental = 3,
    /// Irregular inland Mediterranean sea with peninsulas, bays & central islets.
    Mediterranean = 4,
    /// Organic archipelago of distinct islands — naval warfare & transports required.
    Islands = 5,
    /// Organic ridged-noise meandering river networks with sandy banks & Shallows fords.
    Rivers = 6,
    /// Original AoE 1 "Hügelland" (Hill Country): dry plateaus, lush valleys, minimal water.
    HillCountry = 7,
    /// Original AoE 1 "Engpass" (Narrows): two landmasses joined by narrow chokepoint straits.
    Narrows = 8,
}

impl MapType {
    #[must_use]
    pub const fn label(self) -> &'static str {
        match self {
            Self::Highland => "Hochland",
            Self::Inland => "Binnenland",
            Self::Coastal => "Küste",
            Self::Continental => "Kontinental",
            Self::Mediterranean => "Mittelmeer",
            Self::Islands => "Inseln",
            Self::Rivers => "Flüsse",
            Self::HillCountry => "Hügelland",
            Self::Narrows => "Engpass",
        }
    }
}

/// Configurable Starting Age (original AoE 1 Random Map setting).
#[derive(
    Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Hash, Default, Serialize, Deserialize,
)]
#[repr(u8)]
pub enum StartingAge {
    #[default]
    Stone = 0,
    Tool = 1,
    Bronze = 2,
    Iron = 3,
    /// Starts in Iron Age with all technologies already researched!
    PostIron = 4,
    /// Original 1997 Nomad start: Altsteinzeit, no Town Center, 3 scattered villagers.
    Nomad = 5,
}

impl StartingAge {
    #[must_use]
    pub const fn label(self) -> &'static str {
        match self {
            Self::Stone => "Altsteinzeit (Standard)",
            Self::Tool => "Jungsteinzeit",
            Self::Bronze => "Bronzezeit",
            Self::Iron => "Eisenzeit",
            Self::PostIron => "Nach-Eisenzeit (Alle Techs)",
            Self::Nomad => "Nomade (Altsteinzeit, kein DZ)",
        }
    }
}

/// Configurable Starting Resource stockpile (including classic Deathmatch!).
#[derive(
    Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Hash, Default, Serialize, Deserialize,
)]
#[repr(u8)]
pub enum StartingResources {
    /// Standard AoE 1: 200F / 200W / 0G / 150S
    #[default]
    Default = 0,
    /// Medium: 500F / 500W / 250G / 250S
    Medium = 1,
    /// High: 1000F / 1000W / 750G / 500S
    High = 2,
    /// Classic Deathmatch: 20000F / 20000W / 10000G / 5000S
    Deathmatch = 3,
    /// Classic Nomad Start: no starting Town Center, 3 Villagers & 400 Wood to settle anywhere!
    Nomad = 4,
}

impl StartingResources {
    #[must_use]
    pub const fn amounts(self) -> (u32, u32, u32, u32) {
        match self {
            Self::Default => (200, 200, 0, 150),
            Self::Medium => (500, 500, 250, 250),
            Self::High => (1000, 1000, 750, 500),
            Self::Deathmatch => (20_000, 20_000, 10_000, 5_000),
            Self::Nomad => (200, 400, 0, 150),
        }
    }

    #[must_use]
    pub const fn label(self) -> &'static str {
        match self {
            Self::Default => "Standard (200N/200H/0G/150S)",
            Self::Medium => "Mittel (500N/500H/250G/250S)",
            Self::High => "Hoch (1000N/1000H/750G/500S)",
            Self::Deathmatch => "Deathmatch (20k/20k/10k/5k)",
            Self::Nomad => "Nomaden (kein DZ, 3 Arbeiter, 400H)",
        }
    }
}

/// Five classic AoE 1 AI difficulty levels.
#[derive(
    Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Hash, Default, Serialize, Deserialize,
)]
#[repr(u8)]
pub enum AiDifficulty {
    Easiest = 0,
    Easy = 1,
    #[default]
    Moderate = 2,
    Hard = 3,
    Hardest = 4,
}

impl AiDifficulty {
    #[must_use]
    pub const fn label(self) -> &'static str {
        match self {
            Self::Easiest => "Sehr Leicht",
            Self::Easy => "Leicht",
            Self::Moderate => "Mittel",
            Self::Hard => "Schwer",
            Self::Hardest => "Sehr Schwer",
        }
    }
}

/// Classic AoE 1 victory rules.
#[derive(
    Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Hash, Default, Serialize, Deserialize,
)]
#[repr(u8)]
pub enum VictoryCondition {
    /// Conquest, Wonder countdown, or Ancient Artifact control.
    #[default]
    Standard = 0,
    /// Only total elimination of enemy units & buildings wins.
    Conquest = 1,
    /// First team to reach the Score limit (4000 pts) or last standing wins.
    Score = 2,
    /// Highest score after 30 minutes (or earlier Conquest) wins.
    TimeLimit = 3,
}

impl VictoryCondition {
    #[must_use]
    pub const fn label(self) -> &'static str {
        match self {
            Self::Standard => "Standard (Eroberung/Wunder/Artefakt)",
            Self::Conquest => "Nur Eroberung",
            Self::Score => "Punkte-Sieg (4000 Pkt)",
            Self::TimeLimit => "Zeitlimit (30 Min)",
        }
    }
}

/// Classic AoE 1 Fog of War / Reveal Map option.
#[derive(
    Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Hash, Default, Serialize, Deserialize,
)]
#[repr(u8)]
pub enum RevealMap {
    /// Black Shroud + Fog of War.
    #[default]
    Normal = 0,
    /// Entire map pre-explored, Fog of War still hides enemy movement.
    Explored = 1,
    /// Entire map and all units permanently visible.
    AllVisible = 2,
}

impl RevealMap {
    #[must_use]
    pub const fn label(self) -> &'static str {
        match self {
            Self::Normal => "Normal (Nebel des Krieges)",
            Self::Explored => "Erkundet (Karte bekannt)",
            Self::AllVisible => "Alles sichtbar",
        }
    }
}

/// World generation algorithm selectable in Setup & Lobby.
#[derive(
    Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Hash, Default, Serialize, Deserialize,
)]
#[repr(u8)]
pub enum MapGeneratorStyle {
    /// Authentic classic 1997 Age of Empires random-map layout (open plains, compact wood groves, classic plateaus).
    Original1997 = 0,
    /// Modern Minecraft-inspired 8-layer multi-noise & ridged-river terrain generator.
    #[default]
    ModernNoise = 1,
}

impl MapGeneratorStyle {
    #[must_use]
    pub const fn label(self) -> &'static str {
        match self {
            Self::Original1997 => "Original AoE (1997)",
            Self::ModernNoise => "Modern (Multi-Noise)",
        }
    }
}

/// Classic AoE 1 game speed multiplier.
#[derive(
    Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Hash, Default, Serialize, Deserialize,
)]
#[repr(u8)]
pub enum GameSpeed {
    Slow = 0,
    #[default]
    Normal = 1,
    Fast = 2,
}

impl GameSpeed {
    #[must_use]
    pub const fn label(self) -> &'static str {
        match self {
            Self::Slow => "Langsam (1.0x)",
            Self::Normal => "Normal (1.5x)",
            Self::Fast => "Schnell (2.0x)",
        }
    }
}

/// Classic 8-player AoE 1 color palette.
#[derive(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Hash, Serialize, Deserialize)]
#[repr(u8)]
pub enum PlayerColor {
    Blue = 0,
    Red = 1,
    Yellow = 2,
    Brown = 3,
    Orange = 4,
    Green = 5,
    Grey = 6,
    Cyan = 7,
}

impl PlayerColor {
    pub const ALL: [Self; 8] = [
        Self::Blue,
        Self::Red,
        Self::Yellow,
        Self::Brown,
        Self::Orange,
        Self::Green,
        Self::Grey,
        Self::Cyan,
    ];

    /// RGB color triple for placeholder sprites & UI badges.
    #[must_use]
    pub const fn rgb(self) -> [u8; 3] {
        match self {
            Self::Blue => [40, 100, 220],
            Self::Red => [210, 45, 45],
            Self::Yellow => [235, 205, 40],
            Self::Brown => [145, 90, 45],
            Self::Orange => [235, 135, 35],
            Self::Green => [45, 165, 65],
            Self::Grey => [155, 160, 170],
            Self::Cyan => [45, 195, 205],
        }
    }
}

/// Classic AoE 1 + Rise of Rome civilizations (all 16 with unique gameplay bonuses!).
#[derive(
    Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Hash, Default, Serialize, Deserialize,
)]
#[repr(u8)]
pub enum CivilizationId {
    #[default]
    Greek = 0,
    Egyptian = 1,
    Babylonian = 2,
    Assyrian = 3,
    Minoan = 4,
    Hittite = 5,
    Phoenician = 6,
    Sumerian = 7,
    Persian = 8,
    Shang = 9,
    Yamato = 10,
    Choson = 11,
    Roman = 12,
    Carthaginian = 13,
    Palmyran = 14,
    Macedonian = 15,
}

impl CivilizationId {
    pub const ALL: [Self; 16] = [
        Self::Greek,
        Self::Egyptian,
        Self::Babylonian,
        Self::Assyrian,
        Self::Minoan,
        Self::Hittite,
        Self::Phoenician,
        Self::Sumerian,
        Self::Persian,
        Self::Shang,
        Self::Yamato,
        Self::Choson,
        Self::Roman,
        Self::Carthaginian,
        Self::Palmyran,
        Self::Macedonian,
    ];

    /// The 12 classic Age of Empires (1997) base-game civilizations (without Rise of Rome).
    pub const CLASSIC_1997: [Self; 12] = [
        Self::Greek,
        Self::Egyptian,
        Self::Babylonian,
        Self::Assyrian,
        Self::Minoan,
        Self::Hittite,
        Self::Phoenician,
        Self::Sumerian,
        Self::Persian,
        Self::Shang,
        Self::Yamato,
        Self::Choson,
    ];

    /// Returns `true` for the 4 civilizations introduced in *The Rise of Rome* (1998):
    /// Roman, Carthaginian, Palmyran, Macedonian.
    #[must_use]
    pub const fn is_ror(self) -> bool {
        matches!(
            self,
            Self::Roman | Self::Carthaginian | Self::Palmyran | Self::Macedonian
        )
    }

    /// Ensures a civilization is valid under the active Rise of Rome setting.
    #[must_use]
    pub const fn clamp_for_rules(self, ror_enabled: bool) -> Self {
        if !ror_enabled && self.is_ror() {
            Self::Greek
        } else {
            self
        }
    }

    #[must_use]
    pub const fn label(self) -> &'static str {
        match self {
            Self::Greek => "Griechen",
            Self::Egyptian => "Ägypter",
            Self::Babylonian => "Babylonier",
            Self::Assyrian => "Assyrer",
            Self::Minoan => "Minoer",
            Self::Hittite => "Hethiter",
            Self::Phoenician => "Phönizier",
            Self::Sumerian => "Sumerer",
            Self::Persian => "Perser",
            Self::Shang => "Shang",
            Self::Yamato => "Yamato",
            Self::Choson => "Choson",
            Self::Roman => "Römer",
            Self::Carthaginian => "Karthager",
            Self::Palmyran => "Palmyrer",
            Self::Macedonian => "Makedonier",
        }
    }

    #[must_use]
    pub const fn bonus_summary(self) -> &'static str {
        match self {
            Self::Greek => "Hopliten & Kriegsschiffe +0,3 Felder/s",
            Self::Egyptian => "+20% Goldabbau, Streitwagen +33% HP, Priester +3 Reichweite",
            Self::Babylonian => "+0,2 Stein/s, Mauern & Türme 2x HP",
            Self::Assyrian => "Dorfbewohner +0,4 Felder/s, Bogenschützen schießen alle 1,1 s",
            Self::Minoan => "Schiffe -30% Kosten, Kompositbogen +2 Reichweite, Felder +60 Nahrung",
            Self::Hittite => {
                "Bogenschützen +1 Angriff, Belagerung 2× HP, Kriegsschiffe +4 Reichweite"
            }
            Self::Phoenician => {
                "+15% Holzfällen, Elefanten -25% Kosten, Katapult-Triremen schießen alle 2,9 s"
            }
            Self::Sumerian => "Dorfbewohner +15 HP, Felder +250 Nahrung, Belagerung alle 3,5 s",
            Self::Persian => "+30% Jagd-Tempo, Elefanten +0,5 Felder/s, Felder −75 Nahrung",
            Self::Shang => "Dorfbewohner 40 Nahrung, −40 Startnahrung, Mauern 2× LP",
            Self::Yamato => "Dorfbewohner +0,4 Felder/s, Reiter −25% Kosten, Schiffe +30–33% HP",
            Self::Choson => {
                "Langschwertkämpfer und Legionäre +80 HP, Priester -32% Kosten, Türme +2 Reichweite"
            }
            Self::Roman => {
                "Gebäude −15% außer Mauern und Wundern, Türme −50%, Schwertkämpfer +33% Angriffstempo"
            }
            Self::Carthaginian => "Elefanten & Akademie +25% LP, Transportschiffe +30% Tempo",
            Self::Palmyran => {
                "Dorfbewohner 75 Nahrung, +20% Arbeitstempo und +1 Rüstung, Kamele +25% Tempo, Handel 2× Gold, freie Tribute bei Volksbaum"
            }
            Self::Macedonian => {
                "Nahkämpfer und Arbeiter +2 Sicht, Akademie +2 Geschossrüstung, Belagerung −50%, 4× Bekehrungswiderstand"
            }
        }
    }
}

/// Lobby match settings (mirrors full original AoE 1 Random Map setup).
#[allow(clippy::struct_excessive_bools)]
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct LobbyConfig {
    pub name: String,
    pub map_size: MapSize,
    #[serde(default)]
    pub map_type: MapType,
    /// Supported player count: 2..=8
    pub max_players: u8,
    /// Original AoE 1 default is 50; configurable up to 200 in lobby.
    pub pop_limit: u16,
    /// Optional explicit seed; server generates one if None.
    pub map_seed: Option<u64>,
    #[serde(default)]
    pub starting_age: StartingAge,
    #[serde(default)]
    pub starting_resources: StartingResources,
    #[serde(default)]
    pub victory: VictoryCondition,
    #[serde(default)]
    pub reveal_map: RevealMap,
    #[serde(default)]
    pub ai_difficulty: AiDifficulty,
    #[serde(default)]
    pub game_speed: GameSpeed,
    #[serde(default)]
    pub full_tech_tree: bool,
    #[serde(default = "default_cheats_enabled")]
    pub cheats_enabled: bool,
    #[serde(default = "default_auto_reseed_allowed")]
    pub auto_reseed_allowed: bool,
    #[serde(default)]
    pub map_generator: MapGeneratorStyle,
    /// When enabled, unfilled slots up to `max_players` are populated with AI players at match start.
    #[serde(default)]
    pub fill_with_ai: bool,
    /// Original AoE 1 "Feste Positionen": when true, players spawn in fixed slot order instead of shuffled.
    #[serde(default)]
    pub fixed_positions: bool,
    /// Legacy combined flag (true when either `ror_techs` or `custom_techs` is enabled).
    #[serde(default = "default_tech_ext_enabled")]
    pub extended_techs: bool,
    /// Rise of Rome (1998) technologies enabled (default ON).
    #[serde(default = "default_tech_ext_enabled")]
    pub ror_techs: bool,
    /// Custom remake technologies enabled (default ON).
    #[serde(default = "default_tech_ext_enabled")]
    pub custom_techs: bool,
}

const fn default_cheats_enabled() -> bool {
    true
}

const fn default_auto_reseed_allowed() -> bool {
    true
}

const fn default_tech_ext_enabled() -> bool {
    true
}

impl Default for LobbyConfig {
    fn default() -> Self {
        Self {
            name: "AoE 1 Match".to_string(),
            map_size: MapSize::Medium,
            map_type: MapType::Inland,
            max_players: 8,
            pop_limit: 50,
            map_seed: None,
            starting_age: StartingAge::Stone,
            starting_resources: StartingResources::Default,
            victory: VictoryCondition::Standard,
            reveal_map: RevealMap::Normal,
            ai_difficulty: AiDifficulty::Moderate,
            game_speed: GameSpeed::Normal,
            full_tech_tree: false,
            cheats_enabled: true,
            auto_reseed_allowed: true,
            map_generator: MapGeneratorStyle::ModernNoise,
            fill_with_ai: false,
            fixed_positions: false,
            extended_techs: true,
            ror_techs: true,
            custom_techs: true,
        }
    }
}

impl LobbyConfig {
    /// Clamps lobby parameters into valid protocol bounds.
    #[must_use]
    pub fn sanitized(mut self) -> Self {
        self.max_players = self.max_players.clamp(2, 8);
        self.pop_limit = self.pop_limit.clamp(25, 200);
        if self.name.trim().is_empty() {
            self.name = "AoE 1 Match".to_string();
        } else if self.name.len() > 64 {
            self.name.truncate(64);
        }
        self
    }
}

/// Player slot inside a waiting room (can be a human player or a per-slot AI bot!).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct LobbySlot {
    pub slot_index: u8,
    pub user_id: i64,
    pub username: String,
    pub color: PlayerColor,
    pub team: u8,
    pub civ: CivilizationId,
    pub ready: bool,
    pub is_host: bool,
    #[serde(default)]
    pub is_ai: bool,
    #[serde(default)]
    pub ai_difficulty: AiDifficulty,
}

/// Summary row shown in the lobby browser.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct LobbySummary {
    pub lobby_id: String,
    pub name: String,
    pub host_username: String,
    pub map_size: MapSize,
    #[serde(default)]
    pub map_type: MapType,
    pub current_players: u8,
    pub max_players: u8,
    pub pop_limit: u16,
    pub in_progress: bool,
}

/// Full state of a single lobby room.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct LobbyState {
    pub lobby_id: String,
    pub config: LobbyConfig,
    pub host_user_id: i64,
    pub slots: Vec<LobbySlot>,
    pub in_progress: bool,
}
