package com.maker224.sethu;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertNotNull;
import static org.junit.Assert.assertTrue;

import org.json.JSONArray;
import org.json.JSONObject;
import org.junit.Test;

import java.util.Arrays;
import java.util.List;

/** JVM unit tests for the Android plugin-parity helpers. */
public final class PluginParityTest {
    @Test
    public void identityAdvertisesPluginParityCapabilitiesBothWays() {
        List<String> incoming = Arrays.asList(DeviceIdentity.INCOMING_CAPABILITIES);
        List<String> outgoing = Arrays.asList(DeviceIdentity.OUTGOING_CAPABILITIES);
        String[] required = new String[] {
                NetworkPacket.TYPE_SYSTEM_VOLUME,
                NetworkPacket.TYPE_SYSTEM_VOLUME_REQUEST,
                NetworkPacket.TYPE_CONTACTS_REQUEST_ALL_UIDS_TIMESTAMPS,
                NetworkPacket.TYPE_CONTACTS_REQUEST_VCARDS_BY_UID,
                NetworkPacket.TYPE_CONTACTS_RESPONSE_UIDS_TIMESTAMPS,
                NetworkPacket.TYPE_CONTACTS_RESPONSE_VCARDS,
                NetworkPacket.TYPE_SMS_REQUEST_CONVERSATIONS,
                NetworkPacket.TYPE_SMS_REQUEST_CONVERSATION,
                NetworkPacket.TYPE_SMS_REQUEST,
                NetworkPacket.TYPE_SMS_MESSAGES,
                NetworkPacket.TYPE_SMS_REQUEST_ATTACHMENT,
                NetworkPacket.TYPE_SMS_ATTACHMENT_FILE,
                NetworkPacket.TYPE_MPRIS,
                NetworkPacket.TYPE_MPRIS_REQUEST,
                NetworkPacket.TYPE_RUN_COMMAND,
                NetworkPacket.TYPE_RUN_COMMAND_REQUEST,
                NetworkPacket.TYPE_MOUSEPAD_REQUEST,
                NetworkPacket.TYPE_MOUSEPAD_ECHO,
                NetworkPacket.TYPE_MOUSEPAD_KEYBOARD_STATE,
                NetworkPacket.TYPE_SHARE_REQUEST,
                NetworkPacket.TYPE_SHARE_REQUEST_UPDATE,
                NetworkPacket.TYPE_PRESENTER,
                NetworkPacket.TYPE_DIGITIZER,
                NetworkPacket.TYPE_DIGITIZER_SESSION,
                NetworkPacket.TYPE_SFTP,
                NetworkPacket.TYPE_SFTP_REQUEST
        };
        for (String capability : required) {
            assertTrue("incoming missing " + capability, incoming.contains(capability));
            assertTrue("outgoing missing " + capability, outgoing.contains(capability));
        }
        assertFalse(incoming.contains("kdeconnect.runcommand.output"));
        assertFalse(outgoing.contains("kdeconnect.runcommand.output"));
    }

    @Test
    public void contactVCardHasExpectedFieldsAndEscaping() {
        String vcard = ContactVCard.buildVCard(
                "42",
                "Doe, Jane; Jr",
                Arrays.asList("+1 555 0100", "555-0199"),
                Arrays.asList("jane@example.com"),
                1700000000123L);
        assertTrue(vcard.startsWith("BEGIN:VCARD\r\nVERSION:3.0\r\n"));
        assertTrue(vcard.contains("FN:Doe\\, Jane\\; Jr\r\n"));
        assertTrue(vcard.contains("N:;Doe\\, Jane\\; Jr;;;\r\n"));
        assertTrue(vcard.contains("TEL;TYPE=CELL:+1 555 0100\r\n"));
        assertTrue(vcard.contains("TEL;TYPE=CELL:555-0199\r\n"));
        assertTrue(vcard.contains("EMAIL;TYPE=INTERNET:jane@example.com\r\n"));
        assertTrue(vcard.contains("UID:42\r\n"));
        assertTrue(vcard.contains("X-KDECONNECT-TIMESTAMP:1700000000123\r\n"));
        assertTrue(vcard.endsWith("END:VCARD\r\n"));
        assertEquals("a\\\\b\\;c\\,d\\ne", ContactVCard.escapeValue("a\\b;c,d\r\ne"));
    }

    @Test
    public void runCommandSupportOffersOnlySafeBuiltins() throws Exception {
        String json = RunCommandSupport.commandListJson();
        JSONObject commands = new JSONObject(json);
        assertEquals("Ring phone", commands.getJSONObject("ring").getString("name"));
        assertEquals("ring", commands.getJSONObject("ring").getString("command"));
        assertEquals("Vibrate", commands.getJSONObject("vibrate").getString("name"));
        assertEquals("vibrate", commands.getJSONObject("vibrate").getString("command"));
        assertEquals(2, commands.length());

        List<String> names = RunCommandSupport.parseCommandNames(json);
        assertTrue(names.contains("Ring phone"));
        assertTrue(names.contains("Vibrate"));
        assertTrue(RunCommandSupport.parseCommandNames("not json").isEmpty());
        assertTrue(RunCommandSupport.parseCommandNames("").isEmpty());
        assertNotNull(RunCommandSupport.KEY_RING);
    }

    @Test
    public void systemVolumeNamesMapToExpectedStreams() {
        assertEquals(android.media.AudioManager.STREAM_MUSIC, SystemVolumeSupport.streamForName("Music"));
        assertEquals(android.media.AudioManager.STREAM_RING, SystemVolumeSupport.streamForName("ring"));
        assertEquals(android.media.AudioManager.STREAM_ALARM, SystemVolumeSupport.streamForName("Alarm"));
        assertEquals(android.media.AudioManager.STREAM_NOTIFICATION, SystemVolumeSupport.streamForName("Notification"));
        assertEquals(android.media.AudioManager.STREAM_VOICE_CALL, SystemVolumeSupport.streamForName("Call"));
        assertEquals(android.media.AudioManager.STREAM_SYSTEM, SystemVolumeSupport.streamForName("System"));
        assertEquals(-1, SystemVolumeSupport.streamForName("Unknown"));
        assertEquals(-1, SystemVolumeSupport.streamForName(null));
    }
}
