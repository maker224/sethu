package com.maker224.sethu;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertNull;
import static org.junit.Assert.assertTrue;

import org.junit.Test;

public final class ClipboardPreviewSupportTest {
    @Test
    public void formatsUrlsAsCopiedLinkWithHostOnly() {
        String preview = ClipboardPreviewSupport.format(
                "https://scontent.fvga8-1.fna.fbcdn.net/v/t1.6435-9/abc.jpg?_nc_cat=1&oh=xyz&oe=12345");
        assertEquals("Clipboard: Copied Link • scontent.fvga8-1.fna.fbcdn.net", preview);
        assertTrue(!preview.contains("?"));
        assertTrue(!preview.contains("nc_cat"));
        assertEquals("Clipboard: Copied Link • example.com",
                ClipboardPreviewSupport.format("http://example.com/path?token=secret"));
        assertNull(ClipboardPreviewSupport.clipboardUrlHost("not a url"));
        assertNull(ClipboardPreviewSupport.clipboardUrlHost("mailto:test@example.com"));
    }

    @Test
    public void flattensMultilineTextAndCapsLongPreviews() {
        String preview = ClipboardPreviewSupport.format("line one\nline two\r\n\tline three");
        assertEquals("Clipboard: line one line two line three", preview);
        assertTrue(!preview.contains("\n"));
        String longText = new String(new char[220]).replace('\0', 'a');
        String capped = ClipboardPreviewSupport.format(longText);
        assertTrue(capped.endsWith("…"));
        assertTrue(capped.length() <= "Clipboard: ".length() + ClipboardPreviewSupport.MAX_PLAIN_CHARS);
        assertEquals("Clipboard: (empty)", ClipboardPreviewSupport.format("  \n \t "));
        assertEquals("Clipboard: (empty)", ClipboardPreviewSupport.format(null));
    }
}
