package app.tanqib.field;

import android.Manifest;
import android.content.Intent;
import android.os.Bundle;
import android.speech.RecognitionListener;
import android.speech.RecognizerIntent;
import android.speech.SpeechRecognizer;
import android.speech.tts.TextToSpeech;
import java.util.Locale;
import com.getcapacitor.JSObject;
import com.getcapacitor.PermissionState;
import com.getcapacitor.Plugin;
import com.getcapacitor.PluginCall;
import com.getcapacitor.PluginMethod;
import com.getcapacitor.annotation.CapacitorPlugin;
import com.getcapacitor.annotation.Permission;
import com.getcapacitor.annotation.PermissionCallback;
import java.util.ArrayList;

/** Dictation with Android's speech recognizer. Works offline when the phone has the language's offline pack. */
@CapacitorPlugin(name = "Speech", permissions = { @Permission(strings = { Manifest.permission.RECORD_AUDIO }, alias = "mic") })
public class SpeechPlugin extends Plugin {
    private SpeechRecognizer sr;
    private TextToSpeech tts;
    private boolean ttsReady;

    /** Reads text aloud with the phone's text-to-speech voice. */
    @PluginMethod
    public void speak(PluginCall call) {
        final String text = call.getString("text", "");
        final String lang = call.getString("lang", "ar-SA");
        getActivity().runOnUiThread(() -> {
            if (tts == null) {
                tts = new TextToSpeech(getContext(), st -> {
                    ttsReady = st == TextToSpeech.SUCCESS;
                    if (ttsReady) say(text, lang, call); else call.reject("tts");
                });
            } else if (ttsReady) say(text, lang, call);
            else call.reject("tts");
        });
    }

    private void say(String text, String lang, PluginCall call) {
        int r = tts.setLanguage(Locale.forLanguageTag(lang));
        if (r == TextToSpeech.LANG_MISSING_DATA || r == TextToSpeech.LANG_NOT_SUPPORTED) { call.reject("lang"); return; }
        tts.speak(text, TextToSpeech.QUEUE_FLUSH, null, "tanqib");
        call.resolve();
    }

    @PluginMethod
    public void stopSpeak(PluginCall call) {
        if (tts != null) tts.stop();
        call.resolve();
    }

    @PluginMethod
    public void available(PluginCall call) {
        JSObject r = new JSObject();
        r.put("available", SpeechRecognizer.isRecognitionAvailable(getContext()));
        call.resolve(r);
    }

    @PluginMethod
    public void start(PluginCall call) {
        if (getPermissionState("mic") != PermissionState.GRANTED) {
            requestPermissionForAlias("mic", call, "micDone");
            return;
        }
        listen(call);
    }

    @PermissionCallback
    private void micDone(PluginCall call) {
        if (getPermissionState("mic") == PermissionState.GRANTED) listen(call);
        else call.reject("permission");
    }

    private void emit(String name, String text, boolean fin, int code) {
        JSObject o = new JSObject();
        o.put("text", text);
        o.put("final", fin);
        o.put("code", code);
        notifyListeners(name, o);
    }

    private void listen(PluginCall call) {
        final String lang = call.getString("lang", "ar-SA");
        getActivity().runOnUiThread(() -> {
            try {
                if (sr != null) sr.destroy();
                sr = SpeechRecognizer.createSpeechRecognizer(getContext());
                Intent it = new Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH);
                it.putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL, RecognizerIntent.LANGUAGE_MODEL_FREE_FORM);
                it.putExtra(RecognizerIntent.EXTRA_LANGUAGE, lang);
                it.putExtra(RecognizerIntent.EXTRA_PARTIAL_RESULTS, true);
                it.putExtra(RecognizerIntent.EXTRA_SPEECH_INPUT_COMPLETE_SILENCE_LENGTH_MILLIS, 4000L);
                sr.setRecognitionListener(new RecognitionListener() {
                    @Override public void onResults(Bundle b) {
                        ArrayList<String> m = b.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION);
                        emit("result", m != null && !m.isEmpty() ? m.get(0) : "", true, 0);
                    }
                    @Override public void onPartialResults(Bundle b) {
                        ArrayList<String> m = b.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION);
                        if (m != null && !m.isEmpty()) emit("result", m.get(0), false, 0);
                    }
                    @Override public void onError(int error) { emit("error", "", true, error); }
                    @Override public void onEndOfSpeech() { emit("end", "", true, 0); }
                    @Override public void onReadyForSpeech(Bundle b) { emit("ready", "", false, 0); }
                    @Override public void onBeginningOfSpeech() {}
                    @Override public void onRmsChanged(float v) {}
                    @Override public void onBufferReceived(byte[] b) {}
                    @Override public void onEvent(int t, Bundle b) {}
                });
                sr.startListening(it);
                call.resolve();
            } catch (Exception e) {
                call.reject("Speech failed: " + e.getMessage());
            }
        });
    }

    @PluginMethod
    public void stop(PluginCall call) {
        getActivity().runOnUiThread(() -> {
            if (sr != null) sr.stopListening();
            call.resolve();
        });
    }
}
