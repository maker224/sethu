package com.maker224.sethu;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertNotNull;
import static org.junit.Assert.assertTrue;

import java.util.Arrays;
import java.util.Collections;
import java.util.HashMap;
import java.util.HashSet;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Set;

import org.json.JSONObject;

import org.junit.Test;

public final class SethuServicesSupportTest {
    private static final Set<String> EXPECTED_PLUGIN_IDS = new HashSet<>(Arrays.asList(
            "ping", "battery", "clipboard", "connectivity_report", "share",
            "notifications", "findmyphone", "lockdevice", "runcommand", "mpris",
            "pausemusic", "systemvolume", "mousepad", "presenter", "digitizer",
            "telephony", "sms", "contacts", "sftp", "screensaver_inhibit",
            "automation", "contextbridge"
    ));

    private static Set<String> allNativePackets() {
        Set<String> caps = new HashSet<>();
        for (SethuServicesSupport.Definition definition : SethuServicesSupport.definitions()) {
            caps.addAll(definition.nativePackets);
        }
        return caps;
    }

    private static Set<String> allLegacyPackets() {
        Set<String> caps = new HashSet<>();
        for (SethuServicesSupport.Definition definition : SethuServicesSupport.definitions()) {
            caps.addAll(definition.legacyPackets);
        }
        return caps;
    }

    private static Map<String, SethuServicesSupport.Status> byId(List<SethuServicesSupport.Status> statuses) {
        Map<String, SethuServicesSupport.Status> map = new HashMap<>();
        for (SethuServicesSupport.Status status : statuses) map.put(status.service.id, status);
        return map;
    }

    @Test
    public void catalogCoversEveryLegacyPluginInEightSethuServices() {
        List<SethuServicesSupport.Definition> definitions = SethuServicesSupport.definitions();
        assertEquals(8, definitions.size());
        Set<String> ids = new HashSet<>();
        Set<String> mapped = new HashSet<>();
        int mappedCount = 0;
        for (SethuServicesSupport.Definition definition : definitions) {
            assertTrue(ids.add(definition.id));
            assertFalse(definition.name.isEmpty());
            assertFalse(definition.tagline.isEmpty());
            assertFalse(definition.summary.isEmpty());
            assertFalse(definition.nativePackets.isEmpty());
            assertFalse(definition.legacyPackets.isEmpty());
            mappedCount += definition.pluginIds.size();
            mapped.addAll(definition.pluginIds);
        }
        assertEquals("no legacy plugin belongs to two Sethu services", EXPECTED_PLUGIN_IDS.size(), mappedCount);
        assertEquals(EXPECTED_PLUGIN_IDS, mapped);
        assertEquals(EXPECTED_PLUGIN_IDS, SethuServicesSupport.allPluginIds());
        assertNotNull(SethuServicesSupport.definition("vault"));
        assertEquals("Sethu Vault", SethuServicesSupport.definition("vault").name);
        assertFalse(SethuServicesSupport.definition("sentinel").safetyNote.isEmpty());
    }

    @Test
    public void fullSethuPeerResolvesNativeEnvelopeForAllServices() {
        Set<String> ownServices = new HashSet<>();
        for (SethuServicesSupport.Definition definition : SethuServicesSupport.definitions()) {
            ownServices.add(definition.id);
        }
        List<SethuServicesSupport.Status> statuses = SethuServicesSupport.resolve(
                allNativePackets(), true, ownServices, Collections.emptySet());
        assertEquals(8, statuses.size());
        for (SethuServicesSupport.Status status : statuses) {
            assertEquals(status.service.id, SethuServicesSupport.MODE_NATIVE, status.mode);
            assertTrue(status.enabled);
            assertFalse(status.nativeMatches.isEmpty());
            assertTrue(status.remoteAnnouncedNative);
        }
    }

    @Test
    public void compatibleFallbackPeerResolvesEveryService() {
        List<SethuServicesSupport.Status> statuses = SethuServicesSupport.resolve(
                allLegacyPackets(), true, Collections.emptySet(), Collections.emptySet());
        for (SethuServicesSupport.Status status : statuses) {
            assertEquals(status.service.id, SethuServicesSupport.MODE_COMPATIBLE, status.mode);
            assertTrue(status.nativeMatches.isEmpty());
            assertFalse(status.legacyMatches.isEmpty());
            assertFalse(status.remoteAnnouncedNative);
        }
    }

    @Test
    public void disabledUnavailableAndRemoteAnnouncementTransitions() {
        Set<String> disabled = new HashSet<>(Collections.singletonList("clipboard"));
        Map<String, SethuServicesSupport.Status> withDisabled =
                byId(SethuServicesSupport.resolve(allNativePackets(), true, Collections.emptySet(), disabled));
        assertEquals(SethuServicesSupport.MODE_DISABLED, withDisabled.get("clipboard").mode);
        assertFalse(withDisabled.get("clipboard").enabled);
        int nativeOthers = 0;
        for (SethuServicesSupport.Status status : withDisabled.values()) {
            if (SethuServicesSupport.MODE_NATIVE.equals(status.mode)) nativeOthers++;
        }
        assertEquals(7, nativeOthers);

        Set<String> limitedCaps = new HashSet<>(Arrays.asList(
                NetworkPacket.TYPE_PING, NetworkPacket.TYPE_BATTERY));
        Map<String, SethuServicesSupport.Status> limited =
                byId(SethuServicesSupport.resolve(limitedCaps, true));
        assertEquals(SethuServicesSupport.MODE_COMPATIBLE, limited.get("link").mode);
        assertEquals(SethuServicesSupport.MODE_COMPATIBLE, limited.get("vitals").mode);
        assertEquals(SethuServicesSupport.MODE_UNAVAILABLE, limited.get("clipboard").mode);
        assertEquals(SethuServicesSupport.MODE_UNAVAILABLE, limited.get("vault").mode);
        assertEquals(SethuServicesSupport.MODE_UNAVAILABLE, limited.get("feed").mode);
        assertEquals(SethuServicesSupport.MODE_UNAVAILABLE, limited.get("people").mode);
        assertEquals(SethuServicesSupport.MODE_UNAVAILABLE, limited.get("studio").mode);
        assertEquals(SethuServicesSupport.MODE_UNAVAILABLE, limited.get("sentinel").mode);
        assertEquals("Unavailable", limited.get("studio").modeTitle());
        assertEquals("Compatible", limited.get("link").modeTitle());

        Set<String> remoteNative = new HashSet<>(Arrays.asList("vault", "link"));
        Map<String, SethuServicesSupport.Status> announced = byId(SethuServicesSupport.resolve(
                new HashSet<>(Collections.singletonList(NetworkPacket.TYPE_PING)),
                true, remoteNative, Collections.emptySet()));
        assertEquals(SethuServicesSupport.MODE_NATIVE, announced.get("vault").mode);
        assertTrue(announced.get("vault").remoteAnnouncedNative);
        assertEquals(SethuServicesSupport.MODE_NATIVE, announced.get("link").mode);
        assertTrue(announced.get("link").remoteAnnouncedNative);
        assertEquals(SethuServicesSupport.MODE_UNAVAILABLE, announced.get("feed").mode);

        List<SethuServicesSupport.Status> offline = SethuServicesSupport.resolve(
                Collections.emptySet(), false);
        for (SethuServicesSupport.Status status : offline) {
            assertEquals(SethuServicesSupport.MODE_UNAVAILABLE, status.mode);
        }
    }

    @Test
    public void announcementJsonRoundTripsEveryServiceAsNative() throws Exception {
        JSONObject body = SethuServicesSupport.buildAnnouncementJson(987_654L);
        assertEquals(987_654L, body.getLong("timestampMs"));
        Map<String, String> parsed = SethuServicesSupport.parseAnnouncement(body);
        assertEquals(8, parsed.size());
        for (String id : parsed.keySet()) {
            assertEquals("native", parsed.get(id));
            assertNotNull(SethuServicesSupport.definition(id));
        }
        assertTrue(SethuServicesSupport.parseAnnouncement(new JSONObject()).isEmpty());
        assertTrue(SethuServicesSupport.parseAnnouncement(null).isEmpty());
    }

    @Test
    public void announcementCarriesAccessDiagnosticsWithoutChangingServices() throws Exception {
        Map<String, String> access = new LinkedHashMap<>();
        access.put("notifications", "disabled");
        access.put("sms", "granted");
        JSONObject body = SethuServicesSupport.buildAnnouncementJson(42L, access);
        Map<String, String> services = SethuServicesSupport.parseAnnouncement(body);
        assertEquals(8, services.size());
        assertEquals("native", services.get("feed"));
        Map<String, String> parsedAccess = SethuServicesSupport.parseAccess(body);
        assertEquals("disabled", parsedAccess.get("notifications"));
        assertEquals("granted", parsedAccess.get("sms"));
        assertEquals(2, parsedAccess.size());
        JSONObject legacy = SethuServicesSupport.buildAnnouncementJson(43L);
        assertTrue(SethuServicesSupport.parseAccess(legacy).isEmpty());
    }
}
