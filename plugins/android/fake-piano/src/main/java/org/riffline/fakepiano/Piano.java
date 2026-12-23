package org.riffline.fakepiano;

import android.media.midi.MidiDeviceService;
import android.media.midi.MidiDeviceStatus;
import android.media.midi.MidiReceiver;
import android.os.Handler;
import android.os.Looper;
import android.util.Log;
import java.io.IOException;

/** Plays middle C, D and E over and over, a note every half second, while somebody listens. */
public class Piano extends MidiDeviceService {
    private static final byte[] NOTES = {60, 62, 64};
    private final Handler handler = new Handler(Looper.getMainLooper());
    private boolean playing = false;
    private int step = 0;

    private final Runnable next = new Runnable() {
        @Override public void run() {
            if (!playing) return;
            byte note = NOTES[(step / 2) % NOTES.length];
            byte[] message = step % 2 == 0 ? new byte[] {(byte) 0x90, note, 100} : new byte[] {(byte) 0x80, note, 0};
            step++;
            try {
                getOutputPortReceivers()[0].send(message, 0, message.length);
            } catch (IOException e) {
                Log.w("FakePiano", "nobody took the note", e);
            }
            handler.postDelayed(this, 250);
        }
    };

    @Override public MidiReceiver[] onGetInputPortReceivers() {
        return new MidiReceiver[] {new MidiReceiver() {
            @Override public void onSend(byte[] data, int offset, int count, long timestamp) {
                Log.i("FakePiano", "was sent " + count + " bytes");
            }
        }};
    }

    @Override public void onDeviceStatusChanged(MidiDeviceStatus status) {
        boolean listening = status.getOutputPortOpenCount(0) > 0;
        if (listening == playing) return;
        playing = listening;
        Log.i("FakePiano", playing ? "somebody listens" : "nobody listens any more");
        handler.removeCallbacks(next);
        if (playing) handler.post(next);
    }
}
