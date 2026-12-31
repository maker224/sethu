package com.maker224.sethu;

import java.util.Locale;

/** Validated browser-tab handoff payload for sethu.browser.handoff. */
final class BrowserHandoffSupport {
    final String url;
    final String title;
    final double scroll;

    private BrowserHandoffSupport(String url, String title, double scroll) {
        this.url = url;
        this.title = title;
        this.scroll = scroll;
    }

    static BrowserHandoffSupport parse(String rawUrl, String rawTitle, double rawScroll) {
        if (rawUrl == null) return null;
        String trimmed = rawUrl.trim();
        String lower = trimmed.toLowerCase(Locale.US);
        if (!(lower.startsWith("http://") || lower.startsWith("https://"))) return null;
        int schemeEnd = trimmed.indexOf("://");
        if (schemeEnd < 0 || schemeEnd + 3 >= trimmed.length()) return null;
        String rest = trimmed.substring(schemeEnd + 3);
        if (rest.isEmpty() || rest.startsWith("/")) return null;
        String title = rawTitle == null ? "" : rawTitle.trim();
        if (title.length() > 200) title = title.substring(0, 200);
        double scroll = (Double.isFinite(rawScroll) && rawScroll >= 0.0) ? rawScroll : 0.0;
        return new BrowserHandoffSupport(trimmed, title, scroll);
    }
}
