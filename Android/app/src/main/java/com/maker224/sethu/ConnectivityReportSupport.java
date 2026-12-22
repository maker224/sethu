package com.maker224.sethu;

import org.json.JSONException;
import org.json.JSONObject;

/** Pure helper for KDE Connect connectivity_report packets (cellular signal). */
final class ConnectivityReportSupport {
    private ConnectivityReportSupport() {}

    static String networkTypeName(int telephonyNetworkType) {
        switch (telephonyNetworkType) {
            case 1: case 2: case 16: return "GSM";
            case 3: case 8: case 9: case 10: case 15: return "UMTS";
            case 4: case 5: case 6: case 7: case 12: case 14: return "CDMA";
            case 13: case 19: return "LTE";
            case 20: return "NR";
            case 18: return "IWLAN";
            default: return "UNKNOWN";
        }
    }

    static JSONObject buildReport(int level, String networkType, String carrierName, int slot)
            throws JSONException {
        int clamped = Math.max(0, Math.min(4, level));
        JSONObject signal = new JSONObject();
        signal.put("networkType", networkType == null || networkType.isEmpty() ? "UNKNOWN" : networkType);
        signal.put("signalStrength", clamped);
        if (carrierName != null && !carrierName.isEmpty()) signal.put("name", carrierName);
        signal.put("slot", slot);
        JSONObject strengths = new JSONObject();
        strengths.put(String.valueOf(slot), signal);
        JSONObject body = new JSONObject();
        body.put("signalStrengths", strengths);
        return body;
    }
}
