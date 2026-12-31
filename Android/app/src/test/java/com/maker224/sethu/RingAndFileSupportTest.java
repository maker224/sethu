package com.maker224.sethu;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertTrue;

import org.junit.Test;

public final class RingAndFileSupportTest {
    @Test
    public void ringLabelIsPeerAware() {
        assertEquals("Ring Mac", RingLabelSupport.label("desktop", "moulitholusuri's MacBook Air"));
        assertEquals("Ring Mac", RingLabelSupport.label("desktop", "Mac mini"));
        assertEquals("Ring PC", RingLabelSupport.label("desktop", "DESKTOP-6QJ7CCO"));
        assertEquals("Ring PC", RingLabelSupport.label("windows", "Gaming Rig"));
        assertEquals("Ring Phone", RingLabelSupport.label("phone", "Pixel 9"));
        assertEquals("Ring Tablet", RingLabelSupport.label("tablet", "Galaxy Tab"));
        assertEquals("Ring Mac", RingLabelSupport.label("", ""));
        assertEquals("Ring Mac", SystemSurfacesSupport.tileActionLabel(
                SystemSurfacesSupport.ACTION_RING, "desktop", "MacBook Pro"));
        assertEquals("Ring PC", SystemSurfacesSupport.tileActionLabel(
                SystemSurfacesSupport.ACTION_RING, "desktop", "DESKTOP-6QJ7CCO"));
        assertEquals(SystemSurfacesSupport.ACTION_RING,
                SystemSurfacesSupport.normalizeTileAction("ring"));
        assertTrue(SystemSurfacesSupport.tileState(true, true, "MacBook Pro", "desktop",
                SystemSurfacesSupport.ACTION_RING).contentDescription.contains("Ring Mac"));
    }

    @Test
    public void fileReceivedConfirmationAndDeliveryState() {
        assertEquals("Received report.pdf from CPH1933",
                FileReceivedSupport.confirmationMessage("report.pdf", "CPH1933"));
        assertEquals("Received file from device",
                FileReceivedSupport.confirmationMessage("", ""));
        assertEquals("Delivered report.pdf to CPH1933",
                FileReceivedSupport.deliveredMessage("report.pdf", "CPH1933"));
        SethuState.TransferUi incoming = new SethuState.TransferUi();
        incoming.direction = "incoming";
        incoming.state = "completed";
        assertEquals("Received · verified", FileReceivedSupport.transferStateText(incoming));
        SethuState.TransferUi outgoing = new SethuState.TransferUi();
        outgoing.direction = "outgoing";
        outgoing.state = "completed";
        assertEquals("Sent · confirming…", FileReceivedSupport.transferStateText(outgoing));
        outgoing.deliveryConfirmed = true;
        assertEquals("Delivered", FileReceivedSupport.transferStateText(outgoing));
    }
}
