package com.maker224.sethu;

import java.util.List;

/** Pure vCard 3.0 builder for the contacts plugin. */
final class ContactVCard {
    private ContactVCard() {}

    static String escapeValue(String raw) {
        if (raw == null) return "";
        StringBuilder out = new StringBuilder(raw.length() + 8);
        for (int i = 0; i < raw.length(); i++) {
            char ch = raw.charAt(i);
            switch (ch) {
                case '\\':
                    out.append("\\\\");
                    break;
                case ';':
                    out.append("\\;");
                    break;
                case ',':
                    out.append("\\,");
                    break;
                case '\r':
                    if (i + 1 < raw.length() && raw.charAt(i + 1) == '\n') break;
                    out.append("\\n");
                    break;
                case '\n':
                    out.append("\\n");
                    break;
                default:
                    if (ch < 0x20 && ch != '\t') break;
                    out.append(ch);
                    break;
            }
        }
        return out.toString();
    }

    static String buildVCard(String uid, String name, List<String> phones, List<String> emails, long timestamp) {
        String safeUid = uid == null ? "" : uid.trim();
        String display = name == null ? "" : name.trim();
        if (display.isEmpty() && phones != null) {
            for (String phone : phones) {
                if (phone != null && !phone.trim().isEmpty()) {
                    display = phone.trim();
                    break;
                }
            }
        }
        if (display.isEmpty()) display = safeUid.isEmpty() ? "Contact" : "Contact " + safeUid;
        StringBuilder vcard = new StringBuilder();
        vcard.append("BEGIN:VCARD\r\n");
        vcard.append("VERSION:3.0\r\n");
        vcard.append("FN:").append(escapeValue(display)).append("\r\n");
        vcard.append("N:;").append(escapeValue(display)).append(";;;\r\n");
        if (phones != null) {
            for (String phone : phones) {
                if (phone == null || phone.trim().isEmpty()) continue;
                vcard.append("TEL;TYPE=CELL:").append(escapeValue(phone.trim())).append("\r\n");
            }
        }
        if (emails != null) {
            for (String email : emails) {
                if (email == null || email.trim().isEmpty()) continue;
                vcard.append("EMAIL;TYPE=INTERNET:").append(escapeValue(email.trim())).append("\r\n");
            }
        }
        vcard.append("UID:").append(escapeValue(safeUid)).append("\r\n");
        vcard.append("X-KDECONNECT-TIMESTAMP:").append(timestamp).append("\r\n");
        vcard.append("END:VCARD\r\n");
        return vcard.toString();
    }
}
