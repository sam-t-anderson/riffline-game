package org.riffline.fakepiano;

import android.media.midi.MidiDeviceService;
import android.media.midi.MidiReceiver;
import android.util.Log;

/** Goes by the name of a Launchpad, and says which lights it was sent. */
public class Pads extends MidiDeviceService {
    @Override public MidiReceiver[] onGetInputPortReceivers() {
        return new MidiReceiver[] {new MidiReceiver() {
            @Override public void onSend(byte[] data, int offset, int count, long timestamp) {
                StringBuilder said = new StringBuilder();
                for (int i = 0; i < Math.min(count, 12); i++) said.append(String.format("%02x ", data[offset + i]));
                Log.i("FakePads", "lights: " + said + "(" + count + " bytes)");
            }
        }};
    }
}
