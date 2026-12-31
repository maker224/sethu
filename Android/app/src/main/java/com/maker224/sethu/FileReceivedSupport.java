package com.maker224.sethu;

import java.util.Locale;

/** Pure labels for file-received confirmations and sender delivery ack. */
final class FileReceivedSupport {
    private FileReceivedSupport() {}

    static String confirmationMessage(String filename, String deviceName) {
        String name = filename == null || filename.trim().isEmpty()
                ? "file" : filename.trim();
        String peer = deviceName == null || deviceName.trim().isEmpty()
                ? "device" : deviceName.trim();
        return "Received " + name + " from " + peer;
    }

    static String deliveredMessage(String filename, String deviceName) {
        String name = filename == null || filename.trim().isEmpty()
                ? "file" : filename.trim();
        String peer = deviceName == null || deviceName.trim().isEmpty()
                ? "device" : deviceName.trim();
        return "Delivered " + name + " to " + peer;
    }

    static String transferStateText(SethuState.TransferUi item) {
        if (item == null) return "";
        String state = item.state == null ? "" : item.state.toLowerCase(Locale.US);
        if ("incoming".equals(item.direction) && "completed".equals(state)) {
            return "Received · verified";
        }
        if ("outgoing".equals(item.direction) && "completed".equals(state)) {
            return item.deliveryConfirmed ? "Delivered" : "Sent · confirming…";
        }
        return state;
    }
}
