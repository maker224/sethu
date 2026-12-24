package com.maker224.sethu;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertNull;

import org.junit.Test;

public final class ContinuitySupportTest {
    @Test
    public void detectsVerificationCodesInNotificationText() {
        assertEquals("482910", ContinuitySupport.detectOtp("Your verification code is 482910"));
        assertEquals("482910", ContinuitySupport.detectOtp("482910 is your bank code"));
        assertEquals("1234", ContinuitySupport.detectOtp("OTP: 1234 valid for 5 minutes"));
        assertNull(ContinuitySupport.detectOtp("Your order 123456 has shipped"));
        assertNull(ContinuitySupport.detectOtp(""));
    }

    @Test
    public void classifiesPasteboardKinds() {
        assertEquals("link", ContinuitySupport.classifyPasteboard("https://example.com/a"));
        assertEquals("otp", ContinuitySupport.classifyPasteboard("Your OTP is 482910"));
        assertEquals("code", ContinuitySupport.classifyPasteboard("func hello() {\n return 1\n}"));
        assertEquals("text", ContinuitySupport.classifyPasteboard("plain note"));
    }
    @Test
    public void autoModeMorphsFromMacContextAndManualOverrideLocksMode() {
        assertEquals("trackpad", ContinuitySupport.effectiveRemoteMode("auto", "desktop"));
        assertEquals("media", ContinuitySupport.effectiveRemoteMode("auto", "media"));
        assertEquals("presenter", ContinuitySupport.effectiveRemoteMode("auto", "presentation"));
        assertEquals("actions", ContinuitySupport.effectiveRemoteMode("auto", "code"));
        assertEquals("media", ContinuitySupport.effectiveRemoteMode("media", "code"));
        assertEquals("actions", ContinuitySupport.effectiveRemoteMode("actions", "desktop"));
        assertEquals("presenter", ContinuitySupport.effectiveRemoteMode("presenter", "media"));
        assertEquals("trackpad", ContinuitySupport.effectiveRemoteMode("trackpad", "code"));
        assertEquals("VS Code • Actions Mode",
                ContinuitySupport.remoteHeaderTitle("VS Code", "code", "actions"));
        assertEquals("Mac • Media Mode",
                ContinuitySupport.remoteHeaderTitle("", "media", "media"));
    }

    @Test
    public void actionOutputStateStreamsStdoutStderrAndExitCode() {
        ContinuitySupport.ActionOutputState state = new ContinuitySupport.ActionOutputState();
        state.start(7L, "build", "Build project", "swift build", 1000L);
        assertEquals(true, state.running);
        state.append(java.util.Arrays.asList("Compiling A"), java.util.Arrays.asList());
        state.append(java.util.Arrays.asList("Linking"), java.util.Arrays.asList("warning: deprecation"));
        state.finish(false, 2, 4500L);
        assertEquals(false, state.running);
        assertEquals(true, state.finished);
        assertEquals(false, state.success);
        assertEquals(2, state.exitCode);
        assertEquals(3500L, state.elapsedMs);
        assertEquals("Compiling A\nLinking\nwarning: deprecation", state.outputText());
        state.start(8L, "ping", "Ping", "ping -c 1", 5000L);
        state.append(java.util.Arrays.asList("ok"), java.util.Arrays.asList());
        state.finish(true, 0, 5250L);
        assertEquals(true, state.success);
        assertEquals(0, state.exitCode);
        assertEquals(250L, state.elapsedMs);
        assertEquals("ok", state.outputText());
    }

}
