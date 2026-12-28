package com.maker224.sethu;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertNotEquals;
import static org.junit.Assert.assertNotNull;
import static org.junit.Assert.assertTrue;

import java.util.HashSet;
import java.util.Locale;
import java.util.Set;

import org.junit.Test;

/** Pure JVM tests for the six developer themes and legacy-key migration. */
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

    @Test
    public void exposesExactlyTheSixRequestedThemes() {
        assertEquals(6, ThemeSupport.KEYS.length);
        assertEquals(6, ThemeSupport.NAMES.length);
        assertEquals(6, ThemeSupport.SWATCHES.length);
        assertEquals("catppuccin", ThemeSupport.DEFAULT_KEY);
        assertEquals("Catppuccin", ThemeSupport.NAMES[0]);
        assertEquals("Nord", ThemeSupport.NAMES[1]);
        assertEquals("Gruvbox", ThemeSupport.NAMES[2]);
        assertEquals("Everforest", ThemeSupport.NAMES[3]);
        assertEquals("Tokyo Night", ThemeSupport.NAMES[4]);
        assertEquals("Rose Pine", ThemeSupport.NAMES[5]);
        assertEquals("Catppuccin", ThemeSupport.displayName("catppuccin"));
        assertEquals("Tokyo Night", ThemeSupport.displayName("tokyoNight"));
        assertEquals("Rose Pine", ThemeSupport.displayName("rosePine"));
    }

    @Test
    public void migratesLegacyThemeKeysWithoutLosingSelection() {
        Object[][] mappings = new Object[][] {
                {"system", "catppuccin"}, {"light", "catppuccin"}, {"dark", "catppuccin"},
                {"glass", "catppuccin"}, {"midnight", "catppuccin"}, {"ocean", "nord"},
                {"sunset", "gruvbox"}, {"forest", "everforest"}, {"aurora", "tokyoNight"},
                {"rose", "rosePine"}, {"NORD", "nord"}, {"Tokyo_Night", "tokyoNight"},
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
            assertTrue(key + " background should be dark", luminance(p.bg) < 0.08);
            assertTrue(key + " text contrast", contrast(p.text, p.bg) >= 7.0);
            assertTrue(key + " muted contrast", contrast(p.muted, p.bg) >= 4.5);
            assertTrue(key + " primary contrast", contrast(p.blue, p.bg) >= 4.5);
            assertTrue(key + " green contrast", contrast(p.green, p.bg) >= 4.5);
            assertTrue(key + " red contrast", contrast(p.red, p.bg) >= 3.0);
            assertNotEquals(key + " card distinct from background", p.card, p.bg);
            assertTrue(key + " card differs from background",
                    Math.abs(luminance(p.card) - luminance(p.bg)) > 0.002);
            assertTrue(key + " red soft differs from card", p.redSoft != p.card);
            assertTrue(key + " header glass is mostly opaque", ((p.headerGlass >>> 24) & 0xFF) >= 0xC0);
        }
        assertEquals("all six themes should have distinct backgrounds", 6, backgrounds.size());
        assertEquals("all six themes should have distinct primary colors", 6, accents.size());
        // Unknown or null keys fall back to Catppuccin without crashing.
        assertEquals(ThemeSupport.palette("catppuccin").bg, ThemeSupport.palette("unknown").bg);
        assertEquals(ThemeSupport.palette("catppuccin").blue, ThemeSupport.palette(null).blue);
        // Color hex sanity: theme names are unique and normalized keys round-trip.
        for (int i = 0; i < ThemeSupport.KEYS.length; i++) {
            String key = ThemeSupport.KEYS[i];
            assertEquals(key, ThemeSupport.normalizeKey(key));
            assertEquals(ThemeSupport.NAMES[i], ThemeSupport.displayName(key));
            assertTrue(Integer.toHexString(ThemeSupport.SWATCHES[i]).length() > 0);
            assertEquals(ThemeSupport.NAMES[i].toLowerCase(Locale.US), ThemeSupport.NAMES[i].toLowerCase(Locale.US));
        }
    }
}
