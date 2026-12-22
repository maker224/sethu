package com.maker224.sethu;

import static org.junit.Assert.assertEquals;

import org.json.JSONObject;
import org.junit.Test;

public final class ConnectivityReportSupportTest {
    @Test
    public void mapsNetworkTypesAndBuildsSignalObject() throws Exception {
        assertEquals("LTE", ConnectivityReportSupport.networkTypeName(13));
        assertEquals("NR", ConnectivityReportSupport.networkTypeName(20));
        assertEquals("GSM", ConnectivityReportSupport.networkTypeName(1));
        assertEquals("UNKNOWN", ConnectivityReportSupport.networkTypeName(999));
        JSONObject report = ConnectivityReportSupport.buildReport(9, "LTE", "T-Mobile", 0);
        JSONObject signal = report.getJSONObject("signalStrengths").getJSONObject("0");
        assertEquals("LTE", signal.getString("networkType"));
        assertEquals(4, signal.getInt("signalStrength"));
        assertEquals("T-Mobile", signal.getString("name"));
        assertEquals(0, signal.getInt("slot"));
    }

    @Test
    public void clampsNegativeLevelAndHandlesEmptyCarrier() throws Exception {
        JSONObject report = ConnectivityReportSupport.buildReport(-3, "", "", 1);
        JSONObject signal = report.getJSONObject("signalStrengths").getJSONObject("1");
        assertEquals("UNKNOWN", signal.getString("networkType"));
        assertEquals(0, signal.getInt("signalStrength"));
        assertEquals(false, signal.has("name"));
    }
}
