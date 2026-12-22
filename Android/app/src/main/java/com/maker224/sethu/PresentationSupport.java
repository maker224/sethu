package com.maker224.sethu;

import org.json.JSONException;
import org.json.JSONObject;

/**
 * Pure Java packet-body builders for the Presenter and Digitizer plugins,
 * matching the fields handled by the macOS PresenterPlugin/DigitizerPlugin.
 */
public final class PresentationSupport {
    private PresentationSupport() {}

    public static JSONObject presenterDeltaBody(double dx, double dy) throws JSONException {
        JSONObject body = new JSONObject();
        if (Double.isFinite(dx)) body.put("dx", clampSigned(dx));
        if (Double.isFinite(dy)) body.put("dy", clampSigned(dy));
        return body;
    }

    public static JSONObject presenterStopBody() throws JSONException {
        JSONObject body = new JSONObject();
        body.put("stop", true);
        return body;
    }

    public static JSONObject digitizerSessionStartBody(int width, int height,
                                                       int resolutionX, int resolutionY)
            throws JSONException {
        if (width <= 0 || height <= 0) throw new IllegalArgumentException("Invalid session size");
        JSONObject body = new JSONObject();
        body.put("action", "start");
        body.put("width", width);
        body.put("height", height);
        body.put("resolutionX", Math.max(1, resolutionX));
        body.put("resolutionY", Math.max(1, resolutionY));
        return body;
    }

    public static JSONObject digitizerSessionEndBody() throws JSONException {
        JSONObject body = new JSONObject();
        body.put("action", "end");
        return body;
    }

    public static JSONObject digitizerPointBody(double x, double y, double pressure,
                                                boolean touching, boolean active)
            throws JSONException {
        JSONObject body = new JSONObject();
        body.put("active", active);
        body.put("touching", touching);
        body.put("tool", "Pen");
        if (Double.isFinite(x)) body.put("x", x);
        if (Double.isFinite(y)) body.put("y", y);
        body.put("pressure", clampUnit(pressure));
        return body;
    }

    public static double clampUnit(double value) {
        if (!Double.isFinite(value)) return 0.0;
        if (value < 0.0) return 0.0;
        if (value > 1.0) return 1.0;
        return value;
    }

    public static double clampSigned(double value) {
        if (!Double.isFinite(value)) return 0.0;
        if (value < -1.0) return -1.0;
        if (value > 1.0) return 1.0;
        return value;
    }
}
