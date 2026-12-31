package com.maker224.sethu;

/**
 * Pure-Java theme catalogue and palettes for the developer themes:
 * Catppuccin (Mocha), Nord, Gruvbox (Dark), Everforest (Dark), Tokyo Night
 * (Night), Rose Pine, Liquid Glass and Light. Kept free of Android framework
 * classes so palette completeness and legacy preference migration can be
 * unit-tested on the JVM.
 */
public final class ThemeSupport {
    public static final String DEFAULT_KEY = "catppuccin";

    public static final String[] KEYS = new String[] {
            "catppuccin", "nord", "gruvbox", "everforest", "tokyoNight", "rosePine", "liquidGlass", "light"
    };
    public static final String[] NAMES = new String[] {
            "Catppuccin", "Nord", "Gruvbox", "Everforest", "Tokyo Night", "Rose Pine", "Liquid Glass", "Light"
    };
    public static final String[] SUBTITLES = new String[] {
            "Soothing pastel mocha",
            "Arctic north-bluish dark",
            "Retro warm dark palette",
            "Calm forest green dark",
            "Neon city night blue",
            "Muted rose, pine & iris",
            "Frosted prism & deep translucency",
            "Clean daylight clarity"
    };
    public static final int[] SWATCHES = new int[] {
            0xFFCBA6F7, 0xFF88C0D0, 0xFFFE8019, 0xFFA7C080, 0xFF7AA2F7, 0xFFC4A7E7, 0xFF38BDF8, 0xFFF8FAFC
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
        /** Secondary text color (Liquid Glass: #CBD5E1). */
        public final int secondary;
        /** Secondary highlight color (Liquid Glass: #6366F1 indigo). */
        public final int secondaryAccent;

        Palette(int bg, int card, int border, int text, int muted,
                int blue, int blueSoft, int green, int red, int redSoft,
                int headerGlass, int headerBorder, int[] headerGradient) {
            this(bg, card, border, text, muted, blue, blueSoft, green, red, redSoft,
                    headerGlass, headerBorder, headerGradient, muted, blue);
        }

        Palette(int bg, int card, int border, int text, int muted,
                int blue, int blueSoft, int green, int red, int redSoft,
                int headerGlass, int headerBorder, int[] headerGradient,
                int secondary, int secondaryAccent) {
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
            this.secondary = secondary;
            this.secondaryAccent = secondaryAccent;
        }
    }

    /** True when the normalized theme key is the Liquid Glass theme. */
    public static boolean isLiquidGlass(String raw) {
        return "liquidGlass".equals(normalizeKey(raw));
    }

    /** True for light palettes that need dark system-bar icons. */
    public static boolean isLight(String raw) {
        return "light".equals(normalizeKey(raw));
    }

    public static String subtitle(String raw) {
        String key = normalizeKey(raw);
        for (int i = 0; i < KEYS.length; i++) {
            if (KEYS[i].equals(key)) return SUBTITLES[i];
        }
        return SUBTITLES[0];
    }

    /** Maps legacy saved keys to the closest new theme (never crashes/resets separately). */
    public static String normalizeKey(String raw) {
        if (raw == null) return DEFAULT_KEY;
        String key = raw.trim().toLowerCase(java.util.Locale.US).replace("_", "").replace(" ", "").replace("-", "");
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
            case "liquidglass":
                return "liquidGlass";
            case "light":
            case "daylight":
                return "light";
            case "system":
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
            case "light":
                // Light — crisp daylight surfaces with ink typography and a
                // strong blue accent for AA contrast on cards and background.
                return new Palette(
                        0xFFF4F6FB, 0xFFFFFFFF, 0xFFD8E0EE, 0xFF101828, 0xFF5B677A,
                        0xFF2563EB, 0xFFDBEAFE, 0xFF047857, 0xFFDC2626, 0xFFFEE2E2,
                        0xCCFFFFFF, 0x802563EB,
                        new int[] {0xFFFFFFFF, 0xFFF1F5FD, 0xFF2563EB},
                        0xFF475467, 0xFF4F46E5);
            case "liquidGlass":
                // Liquid Glass — frosted prism & deep translucency. bg is the
                // #0A0F1A canvas; card is #FFFFFF at 8% alpha; border is the
                // 28% specular rim tone; text tokens are #F8FAFC / #CBD5E1 /
                // #94A3B8; accent is #38BDF8 with #6366F1 indigo highlight.
                return new Palette(
                        0xFF0A0F1A, 0x14FFFFFF, 0x47FFFFFF, 0xFFF8FAFC, 0xFF94A3B8,
                        0xFF38BDF8, 0x336366F1, 0xFF4ADE80, 0xFFFB7185, 0x33FB7185,
                        0xB30A0F1A, 0x4738BDF8,
                        new int[] {0xFF0B101B, 0xFF1E3A5F, 0xFF38BDF8},
                        0xFFCBD5E1, 0xFF6366F1);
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
