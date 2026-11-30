use serde::{Deserialize, Serialize};

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct VisualNftGift {
    pub id: String,
    pub title: String,
    pub symbol: String,
    pub number: u32,
    pub total_supply: u32,
    pub model_name: String,
    pub backdrop_name: String,
    pub rarity_permille: u16,
    pub center_hex: String,
    pub edge_hex: String,
    pub accent_hex: String,
    pub pinned: bool,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(default)]
pub struct AyuModConfig {
    // Ghost Mode & AyuGram
    pub ghost_dont_read_messages: bool,
    pub ghost_dont_send_typing: bool,
    pub ghost_hide_online: bool,
    pub ghost_dont_read_stories: bool,
    pub ghost_read_on_reply: bool,
    pub anti_delete: bool,
    pub save_edit_history: bool,
    pub save_ttl_media: bool,
    pub disable_ads: bool,

    // Visual Profile (Local-only)
    pub custom_phone_enabled: bool,
    pub custom_phone: String,
    pub local_premium_badge: bool,
    pub local_verified_badge: bool,
    pub custom_bio_override_enabled: bool,
    pub custom_bio: String,
    pub custom_emoji_status: String,
    pub visual_gifts: Vec<VisualNftGift>,

    // Full Theme & UI Customization
    pub theme_preset: String,
    pub accent_hex: String,
    pub bg_top_hex: String,
    pub bg_bottom_hex: String,
    pub outgoing_top_hex: String,
    pub outgoing_bottom_hex: String,
    pub outgoing_text_hex: String,
    pub incoming_bg_hex: String,
    pub incoming_text_hex: String,
    pub bubble_radius: f64,
    pub avatar_radius_ratio: f64,
    pub font_size: f64,
    pub bubble_glass_opacity: f64,
    pub compact_chat_list: bool,
    pub hide_stories_bar: bool,

    // Full Animation Studio
    pub anim_speed: f64,
    pub spring_response: f64,
    pub spring_damping: f64,
    pub message_anim: String,
    pub gift_anim: String,
    pub hero_parallax: bool,
    pub tab_bounce: bool,
}

impl Default for AyuModConfig {
    fn default() -> Self {
        Self {
            ghost_dont_read_messages: true,
            ghost_dont_send_typing: true,
            ghost_hide_online: true,
            ghost_dont_read_stories: true,
            ghost_read_on_reply: false,
            anti_delete: true,
            save_edit_history: true,
            save_ttl_media: true,
            disable_ads: true,

            custom_phone_enabled: false,
            custom_phone: "+888 0777 0001".to_string(),
            local_premium_badge: true,
            local_verified_badge: false,
            custom_bio_override_enabled: false,
            custom_bio: String::new(),
            custom_emoji_status: "💎".to_string(),
            visual_gifts: vec![
                VisualNftGift {
                    id: "preset_pepe".to_string(),
                    title: "Plush Pepe".to_string(),
                    symbol: "🐸".to_string(),
                    number: 777,
                    total_supply: 2800,
                    model_name: "Emerald Crown".to_string(),
                    backdrop_name: "Cyber Mint".to_string(),
                    rarity_permille: 15,
                    center_hex: "#16A34A".to_string(),
                    edge_hex: "#052E16".to_string(),
                    accent_hex: "#4ADE80".to_string(),
                    pinned: true,
                },
                VisualNftGift {
                    id: "preset_cap".to_string(),
                    title: "Durov's Cap".to_string(),
                    symbol: "🧢".to_string(),
                    number: 1,
                    total_supply: 4999,
                    model_name: "Obsidian Gold".to_string(),
                    backdrop_name: "Royal Night".to_string(),
                    rarity_permille: 8,
                    center_hex: "#1D4ED8".to_string(),
                    edge_hex: "#090D1A".to_string(),
                    accent_hex: "#60A5FA".to_string(),
                    pinned: true,
                },
            ],

            theme_preset: "Ayu Emerald".to_string(),
            accent_hex: "#22C55E".to_string(),
            bg_top_hex: "#080C10".to_string(),
            bg_bottom_hex: "#020406".to_string(),
            outgoing_top_hex: "#15803D".to_string(),
            outgoing_bottom_hex: "#14532D".to_string(),
            outgoing_text_hex: "#FFFFFF".to_string(),
            incoming_bg_hex: "#161B22".to_string(),
            incoming_text_hex: "#F3F4F6".to_string(),
            bubble_radius: 18.0,
            avatar_radius_ratio: 0.5,
            font_size: 15.5,
            bubble_glass_opacity: 0.94,
            compact_chat_list: false,
            hide_stories_bar: false,

            anim_speed: 1.0,
            spring_response: 0.36,
            spring_damping: 0.78,
            message_anim: "slide_pop".to_string(),
            gift_anim: "holo_orbit".to_string(),
            hero_parallax: true,
            tab_bounce: true,
        }
    }
}
