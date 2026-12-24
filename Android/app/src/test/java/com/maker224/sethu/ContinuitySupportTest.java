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
}
