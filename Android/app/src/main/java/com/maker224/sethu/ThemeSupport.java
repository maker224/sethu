package com.maker224.sethu;

/**
 * Pure-Java theme catalogue and palettes for the six developer themes:
 * Catppuccin (Mocha), Nord, Gruvbox (Dark), Everforest (Dark), Tokyo Night
 * (Night) and Rose Pine. Kept free of Android framework classes so palette
 * completeness and legacy preference migration can be unit-tested on the JVM.
 */
public final class ThemeSupport {
    public static final String DEFAULT_KEY = "catppuccin";

    public static final String[] KEYS = new String[] {
            "catppuccin", "nord", "gruvbox", "everforest", "tokyoNight", "rosePine"
    };
    public static final String[] NAMES = new String[] {
            "Catppuccin", "Nord", "Gruvbox", "Everforest", "Tokyo Night", "Rose Pine"
    };
    public static final int[] SWATCHES = new int[] {
            0xFFCBA6F7, 0xFF88C0D0, 0xFFFE8019, 0xFFA7C080, 0xFF7AA2F7, 0xFFC4A7E7
    };

    private ThemeSupport() {}

    public static final class Palette {
        public final int bg;
        public final int card;
        public final int border;
        public final int text;
        public final int muted;
        public final int blue;
        public final int blueSoft;
        public final int green;
        public final int red;
        public final int redSoft;
        public final int headerGlass;
        public final int headerBorder;
        public final int[] headerGradient;

        Palette(int bg, int card, int border, int text, int muted,
                int blue, int blueSoft, int green, int red, int redSoft,
                int headerGlass, int headerBorder, int[] headerGradient) {
            this.bg = bg;
            this.card = card;
            this.border = border;
            this.text = text;
            this.muted = muted;
            this.blue = blue;
            this.blueSoft = blueSoft;
            this.green = green;
            this.red = red;
            this.redSoft = redSoft;
            this.headerGlass = headerGlass;
            this.headerBorder = headerBorder;
            this.headerGradient = headerGradient;
        }
    }

    /** Maps legacy saved keys to the closest new theme (never crashes/resets separately). */
    public static String normalizeKey(String raw) {
        if (raw == null) return DEFAULT_KEY;
        String key = raw.trim().toLowerCase(java.util.Locale.US).replace("_", "").replace(" ", "");
        switch (key) {
            case "catppuccin":
                return "catppuccin";
            case "nord":
            case "ocean":
                return "nord";
            case "gruvbox":
            case "sunset":
                return "gruvbox";
            case "everforest":
            case "forest":
                return "everforest";
            case "tokyonight":
            case "aurora":
                return "tokyoNight";
            case "rosepine":
            case "rose":
                return "rosePine";
            case "system":
            case "light":
            case "dark":
            case "glass":
            case "midnight":
            default:
                return DEFAULT_KEY;
        }
    }

    public static String displayName(String raw) {
        String key = normalizeKey(raw);
        for (int i = 0; i < KEYS.length; i++) {
            if (KEYS[i].equals(key)) return NAMES[i];
        }
        return NAMES[0];
    }

    public static Palette palette(String raw) {
        String key = normalizeKey(raw);
        switch (key) {
            case "nord":
                // Nord Polar Night / Snow Storm / Frost (nordtheme.com)
                return new Palette(
                        0xFF2E3440, 0xFF3B4252, 0xFF4C566A, 0xFFECEFF4, 0xFFD8DEE9,
                        0xFF88C0D0, 0xFF434C5E, 0xFFA3BE8C, 0xFFBF616A, 0xFF46343C,
                        0xCC3B4252, 0x8088C0D0,
                        new int[] {0xFF2E3440, 0xFF434C5E, 0xFF5E81AC});
            case "gruvbox":
                // Gruvbox Dark Medium (gruvbox.org)
                return new Palette(
                        0xFF282828, 0xFF3C3836, 0xFF504945, 0xFFEBDBB2, 0xFFA89984,
                        0xFFFE8019, 0xFF504945, 0xFFB8BB26, 0xFFFB4934, 0xFF4A2D26,
                        0xCC3C3836, 0x80FE8019,
                        new int[] {0xFF282828, 0xFF504945, 0xFFD65D0E});
            case "everforest":
                // Everforest Dark Medium (everforest.vercel.app)
                return new Palette(
                        0xFF272E33, 0xFF2E383C, 0xFF414B50, 0xFFD3C6AA, 0xFF9DA9A0,
                        0xFFA7C080, 0xFF374145, 0xFFA7C080, 0xFFE67E80, 0xFF463438,
                        0xCC2E383C, 0x80A7C080,
                        new int[] {0xFF272E33, 0xFF374145, 0xFF7FBBB3});
            case "tokyoNight":
                // Tokyo Night — Night (tokyonight.nvim)
                return new Palette(
                        0xFF1A1B26, 0xFF24283B, 0xFF3B4261, 0xFFC0CAF5, 0xFF9AA5CE,
                        0xFF7AA2F7, 0xFF292E42, 0xFF9ECE6A, 0xFFF7768E, 0xFF3A2330,
                        0xCC24283B, 0x807AA2F7,
                        new int[] {0xFF1A1B26, 0xFF292E42, 0xFF7AA2F7});
            case "rosePine":
                // Rosé Pine main dark (rosepinetheme.com)
                return new Palette(
                        0xFF191724, 0xFF1F1D2E, 0xFF403D52, 0xFFE0DEF4, 0xFF908CAA,
                        0xFFC4A7E7, 0xFF26233A, 0xFF9CCFD8, 0xFFEB6F92, 0xFF3A2330,
                        0xCC1F1D2E, 0x80C4A7E7,
                        new int[] {0xFF191724, 0xFF26233A, 0xFF31748F});
            case "catppuccin":
            default:
                // Catppuccin Mocha (catppuccin.com)
                return new Palette(
                        0xFF11111B, 0xFF1E1E2E, 0xFF313244, 0xFFCDD6F4, 0xFFA6ADC8,
                        0xFFCBA6F7, 0xFF313244, 0xFFA6E3A1, 0xFFF38BA8, 0xFF3F2430,
                        0xCC1E1E2E, 0x80CBA6F7,
                        new int[] {0xFF1E1E2E, 0xFF313244, 0xFFCBA6F7});
        }
    }
}
