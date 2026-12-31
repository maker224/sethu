package com.maker224.sethu;

import android.annotation.SuppressLint;
import android.app.PendingIntent;
import android.content.Intent;
import android.content.SharedPreferences;
import android.graphics.drawable.Icon;
import android.os.Build;
import android.os.Handler;
import android.os.Looper;
import android.service.quicksettings.Tile;
import android.service.quicksettings.TileService;
import android.widget.Toast;

/**
 * Quick Settings tile for Sethu. Live state reflects the paired Mac link:
 * ACTIVE with the Mac's name while online on LAN, INACTIVE/Disconnected
 * offline. Single tap runs the Settings-selected quick action; long press
 * opens the Bridge tab.
 */
public final class SethuTileService extends TileService {
    private final Handler mainHandler = new Handler(Looper.getMainLooper());
    private boolean listening = false;
    private static volatile SethuTileService activeInstance;

    private final SethuCore.Listener coreListener = new SethuCore.Listener() {
        @Override public void onSethuStateChanged() {
            mainHandler.post(SethuTileService.this::updateTileFromState);
        }
    };

    static void notifyStateChanged() {
        SethuTileService service = activeInstance;
        if (service != null) service.mainHandler.post(service::updateTileFromState);
    }

    @Override
    public void onStartListening() {
        super.onStartListening();
        listening = true;
        activeInstance = this;
        SethuCore core = SethuCore.get(this);
        core.ensureStarted();
        core.addListener(coreListener);
        updateTileFromState();
    }

    @Override
    public void onStopListening() {
        listening = false;
        if (activeInstance == this) activeInstance = null;
        try { SethuCore.get(this).removeListener(coreListener); } catch (Exception ignored) {}
        super.onStopListening();
    }

    @Override
    public void onTileAdded() {
        super.onTileAdded();
        updateTileFromState();
    }

    @Override
    public void onClick() {
        super.onClick();
        unlockAndRun(this::performPrimaryAction);
    }

    private String tileAction() {
        SharedPreferences prefs = getSharedPreferences(SystemSurfacesSupport.PREFS_TILE, MODE_PRIVATE);
        return SystemSurfacesSupport.normalizeTileAction(
                prefs.getString(SystemSurfacesSupport.KEY_TILE_ACTION, SystemSurfacesSupport.ACTION_CLIPBOARD));
    }

    private void performPrimaryAction() {
        SethuCore core = SethuCore.get(this);
        core.ensureStarted();
        String action = tileAction();
        switch (action) {
            case SystemSurfacesSupport.ACTION_STEP_AWAY: {
                SethuState.UiSnapshot snapshot = core.getSnapshot();
                String peerId = snapshot.bridge == null ? "" : snapshot.bridge.peerId;
                boolean sent = peerId != null && !peerId.isEmpty() && core.sendStepAway(peerId);
                if (!sent) {
                    toast("Enable Step Away Lock in Sethu Bridge first");
                }
                break;
            }
            case SystemSurfacesSupport.ACTION_RING: {
                SethuState.UiSnapshot snapshot = core.getSnapshot();
                String peerId = snapshot.bridge == null ? "" : snapshot.bridge.peerId;
                if (peerId == null || peerId.isEmpty()) {
                    toast("Connect and pair a device first");
                } else {
                    core.sendFindMyPhone(peerId);
                }
                break;
            }
            case SystemSurfacesSupport.ACTION_DROP:
                openMainActivity(true, null);
                break;
            default:
                if (!core.pushCachedClipboardToMac()) {
                    toast("Open Sethu and copy text first, then tap again");
                }
                break;
        }
        updateTileFromState();
    }

    @SuppressLint("StartActivityAndCollapseDeprecated")
    private void openMainActivity(boolean openDrop, String tab) {
        Intent intent = new Intent(this, MainActivity.class)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK | Intent.FLAG_ACTIVITY_SINGLE_TOP);
        if (openDrop) intent.putExtra(SystemSurfacesSupport.EXTRA_OPEN_DROP, true);
        if (tab != null) intent.putExtra(SystemSurfacesSupport.EXTRA_OPEN_TAB, tab);
        try {
            if (Build.VERSION.SDK_INT >= 34) {
                PendingIntent pending = PendingIntent.getActivity(this,
                        openDrop ? 41 : 42, intent,
                        PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE);
                startActivityAndCollapse(pending);
            } else {
                startActivityAndCollapse(intent);
            }
        } catch (Exception e) {
            try {
                startActivity(intent);
            } catch (Exception ignored) {}
        }
    }

    private void updateTileFromState() {
        if (!listening) return;
        try {
            Tile tile = getQsTile();
            if (tile == null) return;
            SethuState.UiSnapshot snapshot = SethuCore.get(this).getSnapshot();
            SethuState.BridgeUi bridge = snapshot.bridge;
            SystemSurfacesSupport.TileState state = SystemSurfacesSupport.tileState(
                    bridge != null && bridge.connected,
                    bridge != null && bridge.paired,
                    bridge == null ? "" : bridge.peerName,
                    bridge == null ? "" : bridge.peerType,
                    tileAction());
            tile.setState(state.active ? Tile.STATE_ACTIVE : Tile.STATE_INACTIVE);
            if (Build.VERSION.SDK_INT >= 29) {
                tile.setLabel(state.label);
                tile.setSubtitle(state.subtitle);
                tile.setContentDescription(state.contentDescription);
            } else {
                tile.setLabel(state.active ? state.label + " · " + state.subtitle : state.label);
            }
            tile.setIcon(Icon.createWithResource(this, R.drawable.ic_tile_sethu));
            tile.updateTile();
        } catch (Exception ignored) {}
    }

    private void toast(String message) {
        try {
            Toast.makeText(this, message, Toast.LENGTH_SHORT).show();
        } catch (Exception ignored) {}
    }
}
