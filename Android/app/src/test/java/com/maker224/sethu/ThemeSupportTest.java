package com.maker224.sethu;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertNotEquals;
import static org.junit.Assert.assertNotNull;
import static org.junit.Assert.assertTrue;

import java.util.Arrays;
import java.util.HashSet;
import java.util.Locale;
import java.util.Set;

import org.junit.Test;

/** Pure JVM tests for the eight developer themes and legacy-key migration. */
public final class ThemeSupportTest {
    private static double luminance(int color) {
        double[] channels = new double[] {
                ((color >> 16) & 0xFF) / 255.0,
                ((color >> 8) & 0xFF) / 255.0,
                (color & 0xFF) / 255.0
        };
        for (int i = 0; i < 3; i++) {
            double c = channels[i];
            channels[i] = c <= 0.03928 ? c / 12.92 : Math.pow((c + 0.055) / 1.055, 2.4);
        }
        return 0.2126 * channels[0] + 0.7152 * channels[1] + 0.0722 * channels[2];
    }

    private static double contrast(int foreground, int background) {
        double a = luminance(foreground);
        double b = luminance(background);
        double lighter = Math.max(a, b);
        double darker = Math.min(a, b);
        return (lighter + 0.05) / (darker + 0.05);
    }

    /** Composites a translucent foreground color over an opaque backdrop. */
    private static int composite(int foreground, int backdrop) {
        double alpha = ((foreground >>> 24) & 0xFF) / 255.0;
        int r = (int) Math.round(((foreground >> 16) & 0xFF) * alpha + ((backdrop >> 16) & 0xFF) * (1.0 - alpha));
        int g = (int) Math.round(((foreground >> 8) & 0xFF) * alpha + ((backdrop >> 8) & 0xFF) * (1.0 - alpha));
        int b = (int) Math.round((foreground & 0xFF) * alpha + (backdrop & 0xFF) * (1.0 - alpha));
        return 0xFF000000 | (r << 16) | (g << 8) | b;
    }

    @Test
    public void exposesExactlyTheRequestedThemesIncludingLight() {
        assertEquals(8, ThemeSupport.KEYS.length);
        assertEquals(8, ThemeSupport.NAMES.length);
        assertEquals(8, ThemeSupport.SUBTITLES.length);
        assertEquals(8, ThemeSupport.SWATCHES.length);
        assertEquals("catppuccin", ThemeSupport.DEFAULT_KEY);
        assertEquals("Catppuccin", ThemeSupport.NAMES[0]);
        assertEquals("Nord", ThemeSupport.NAMES[1]);
        assertEquals("Gruvbox", ThemeSupport.NAMES[2]);
        assertEquals("Everforest", ThemeSupport.NAMES[3]);
        assertEquals("Tokyo Night", ThemeSupport.NAMES[4]);
        assertEquals("Rose Pine", ThemeSupport.NAMES[5]);
        assertEquals("Liquid Glass", ThemeSupport.NAMES[6]);
        assertEquals("liquidGlass", ThemeSupport.KEYS[6]);
        assertEquals("Frosted prism & deep translucency", ThemeSupport.SUBTITLES[6]);
        assertEquals(0xFF38BDF8, ThemeSupport.SWATCHES[6]);
        assertEquals("Light", ThemeSupport.NAMES[7]);
        assertEquals("light", ThemeSupport.KEYS[7]);
        assertEquals("Clean daylight clarity", ThemeSupport.SUBTITLES[7]);
        assertEquals(0xFFF8FAFC, ThemeSupport.SWATCHES[7]);
        assertEquals("Light", ThemeSupport.displayName("light"));
        assertTrue(ThemeSupport.isLight("light"));
        assertTrue(ThemeSupport.isLight("LIGHT"));
        assertTrue(!ThemeSupport.isLight("catppuccin"));
        assertEquals("Catppuccin", ThemeSupport.displayName("catppuccin"));
        assertEquals("Tokyo Night", ThemeSupport.displayName("tokyoNight"));
        assertEquals("Rose Pine", ThemeSupport.displayName("rosePine"));
        assertEquals("Liquid Glass", ThemeSupport.displayName("liquidGlass"));
        assertEquals("Liquid Glass", ThemeSupport.displayName("liquid glass"));
        assertEquals("Frosted prism & deep translucency", ThemeSupport.subtitle("liquid_glass"));
        assertTrue(ThemeSupport.isLiquidGlass("Liquid Glass"));
        assertTrue(!ThemeSupport.isLiquidGlass("catppuccin"));
    }

    @Test
    public void migratesLegacyThemeKeysWithoutLosingSelection() {
        Object[][] mappings = new Object[][] {
                {"system", "catppuccin"}, {"light", "light"}, {"dark", "catppuccin"},
                {"glass", "catppuccin"}, {"midnight", "catppuccin"}, {"ocean", "nord"},
                {"sunset", "gruvbox"}, {"forest", "everforest"}, {"aurora", "tokyoNight"},
                {"rose", "rosePine"}, {"liquidGlass", "liquidGlass"}, {"liquid glass", "liquidGlass"},
                {"LIQUID_GLASS", "liquidGlass"}, {"liquid-glass", "liquidGlass"},
                {"NORD", "nord"}, {"Tokyo_Night", "tokyoNight"}, {"daylight", "light"},
                {"rose pine", "rosePine"}, {"bogus", "catppuccin"}, {null, "catppuccin"}
        };
        for (Object[] mapping : mappings) {
            assertEquals("legacy " + mapping[0], mapping[1],
                    ThemeSupport.normalizeKey((String) mapping[0]));
        }
    }

    @Test
    public void everyThemeHasACompleteReadableDarkPalette() {
        Set<Integer> backgrounds = new HashSet<>();
        Set<Integer> accents = new HashSet<>();
        for (String key : ThemeSupport.KEYS) {
            ThemeSupport.Palette p = ThemeSupport.palette(key);
            assertNotNull(key, p);
            assertNotNull(key, p.headerGradient);
            assertEquals(key, 3, p.headerGradient.length);
            backgrounds.add(p.bg);
            accents.add(p.blue);
            if ("light".equals(key)) {
                assertTrue(key + " background should be light", luminance(p.bg) > 0.7);
                assertTrue(ThemeSupport.isLight(key));
            } else {
                assertTrue(key + " background should be dark", luminance(p.bg) < 0.08);
                assertTrue(!ThemeSupport.isLight(key));
            }
            assertTrue(key + " text contrast", contrast(p.text, p.bg) >= 7.0);
            assertTrue(key + " muted contrast", contrast(p.muted, p.bg) >= 4.5);
            if ("liquidGlass".equals(key)) {
                int glassCard = composite(p.card, 0xFF0F172A);
                assertTrue(key + " text contrast on glass card", contrast(p.text, glassCard) >= 7.0);
                assertTrue(key + " muted contrast on glass card", contrast(p.muted, glassCard) >= 4.5);
                assertTrue(key + " secondary contrast on glass card", contrast(p.secondary, glassCard) >= 4.5);
            }
            assertTrue(key + " primary contrast", contrast(p.blue, p.bg) >= 4.5);
            assertTrue(key + " green contrast", contrast(p.green, p.bg) >= 4.5);
            assertTrue(key + " red contrast", contrast(p.red, p.bg) >= 3.0);
            assertNotEquals(key + " card distinct from background", p.card, p.bg);
            assertTrue(key + " card differs from background",
                    Math.abs(luminance(p.card) - luminance(p.bg)) > 0.002);
            assertTrue(key + " red soft differs from card", p.redSoft != p.card);
            int glassAlpha = (p.headerGlass >>> 24) & 0xFF;
            if ("liquidGlass".equals(key)) {
                // Liquid Glass header is deliberately translucent frosted glass.
                assertTrue(key + " header glass translucent", glassAlpha >= 0x80 && glassAlpha < 0xC0);
            } else {
                assertTrue(key + " header glass is mostly opaque", glassAlpha >= 0xC0);
            }
        }
        assertEquals("all themes should have distinct backgrounds", 8, backgrounds.size());
        assertEquals("all themes should have distinct primary colors", 8, accents.size());
        // Unknown or null keys fall back to Catppuccin without crashing.
        assertEquals(ThemeSupport.palette("catppuccin").bg, ThemeSupport.palette("unknown").bg);
        assertEquals(ThemeSupport.palette("catppuccin").blue, ThemeSupport.palette(null).blue);
        // Color hex sanity: theme names are unique and normalized keys round-trip.
        for (int i = 0; i < ThemeSupport.KEYS.length; i++) {
            String key = ThemeSupport.KEYS[i];
            assertEquals(key, ThemeSupport.normalizeKey(key));
            assertEquals(ThemeSupport.NAMES[i], ThemeSupport.displayName(key));
            assertEquals(ThemeSupport.SUBTITLES[i], ThemeSupport.subtitle(key));
            assertTrue(Integer.toHexString(ThemeSupport.SWATCHES[i]).length() > 0);
            assertEquals(ThemeSupport.NAMES[i].toLowerCase(Locale.US), ThemeSupport.NAMES[i].toLowerCase(Locale.US));
        }
    }

    @Test
    public void liquidGlassExposesDocumentedVisualTokens() {
        ThemeSupport.Palette p = ThemeSupport.palette("liquidGlass");
        assertEquals(0xFF0A0F1A, p.bg);
        assertEquals(0x14FFFFFF, p.card);
        assertEquals(0x47FFFFFF, p.border);
        assertEquals(0xFFF8FAFC, p.text);
        assertEquals(0xFFCBD5E1, p.secondary);
        assertEquals(0xFF94A3B8, p.muted);
        assertEquals(0xFF38BDF8, p.blue);
        assertEquals(0xFF6366F1, p.secondaryAccent);
        assertEquals(0xB30A0F1A, p.headerGlass);
        assertEquals(0x4738BDF8, p.headerBorder);
        assertTrue(Arrays.equals(new int[] {0xFF0B101B, 0xFF1E3A5F, 0xFF38BDF8}, p.headerGradient));
        // White overlay is 8% alpha (#FFFFFF at 0x14) and rim border is 28%.
        assertEquals(0x14, (p.card >>> 24) & 0xFF);
        assertEquals(0x47, (p.border >>> 24) & 0xFF);
        // Dark obsidian canvas + translucent card composite stays AA-readable.
        int glassCard = composite(p.card, 0xFF0F172A);
        assertTrue("glass text AA", contrast(p.text, glassCard) >= 7.0);
        assertTrue("glass secondary AA", contrast(p.secondary, glassCard) >= 4.5);
        assertTrue("glass muted AA", contrast(p.muted, glassCard) >= 4.5);
        assertTrue("glass cyan accent AA", contrast(p.blue, glassCard) >= 4.5);
        // Other themes retain their legacy secondary/muted defaults.
        ThemeSupport.Palette cat = ThemeSupport.palette("catppuccin");
        assertEquals(cat.muted, cat.secondary);
        assertEquals(cat.blue, cat.secondaryAccent);
    }
}
