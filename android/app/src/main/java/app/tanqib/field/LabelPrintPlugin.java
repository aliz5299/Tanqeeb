package app.tanqib.field;

import android.content.Intent;
import android.graphics.Bitmap;
import android.graphics.BitmapFactory;
import android.net.Uri;
import android.util.Base64;
import androidx.core.content.FileProvider;
import androidx.print.PrintHelper;
import com.getcapacitor.Plugin;
import com.getcapacitor.PluginCall;
import com.getcapacitor.PluginMethod;
import com.getcapacitor.annotation.CapacitorPlugin;
import java.io.File;
import java.io.FileOutputStream;

/** Prints or shares a label image made by the page (a PNG as a data URL or bare base64). */
@CapacitorPlugin(name = "LabelPrint")
public class LabelPrintPlugin extends Plugin {

    private Bitmap decode(PluginCall call) {
        String data = call.getString("image");
        if (data == null || data.isEmpty()) return null;
        int comma = data.indexOf(',');
        if (data.startsWith("data:") && comma > 0) data = data.substring(comma + 1);
        byte[] bytes = Base64.decode(data, Base64.DEFAULT);
        return BitmapFactory.decodeByteArray(bytes, 0, bytes.length);
    }

    /** Opens Android's print dialog: any printer with a print service, or Save as PDF. */
    @PluginMethod
    public void print(PluginCall call) {
        Bitmap bmp = decode(call);
        if (bmp == null) { call.reject("No label image"); return; }
        String name = call.getString("name", "tanqib-label");
        getActivity().runOnUiThread(() -> {
            try {
                PrintHelper helper = new PrintHelper(getActivity());
                helper.setScaleMode(PrintHelper.SCALE_MODE_FIT);
                helper.setColorMode(Boolean.TRUE.equals(call.getBoolean("color", false)) ? PrintHelper.COLOR_MODE_COLOR : PrintHelper.COLOR_MODE_MONOCHROME);
                helper.printBitmap(name, bmp);
                call.resolve();
            } catch (Exception e) {
                call.reject("Print failed: " + e.getMessage());
            }
        });
    }

    /** Sends the label image to another app, such as a label printer's app. */
    @PluginMethod
    public void share(PluginCall call) {
        Bitmap bmp = decode(call);
        if (bmp == null) { call.reject("No label image"); return; }
        String name = call.getString("name", "tanqib-label").replaceAll("[^A-Za-z0-9_-]", "_");
        try {
            File dir = new File(getContext().getCacheDir(), "labels");
            if (!dir.exists()) dir.mkdirs();
            File f = new File(dir, name + ".png");
            try (FileOutputStream out = new FileOutputStream(f)) {
                bmp.compress(Bitmap.CompressFormat.PNG, 100, out);
            }
            Uri uri = FileProvider.getUriForFile(getContext(), getContext().getPackageName() + ".fileprovider", f);
            Intent send = new Intent(Intent.ACTION_SEND);
            send.setType("image/png");
            send.putExtra(Intent.EXTRA_STREAM, uri);
            send.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION);
            Intent chooser = Intent.createChooser(send, call.getString("title", "Label"));
            chooser.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK);
            getActivity().startActivity(chooser);
            call.resolve();
        } catch (Exception e) {
            call.reject("Share failed: " + e.getMessage());
        }
    }
    /** Saves a file the page made (base64) and offers it to other apps: Files, Drive, email, WhatsApp. */
    @PluginMethod
    public void shareFile(PluginCall call) {
        String data = call.getString("data");
        String name = call.getString("name", "tanqib.txt");
        String mime = call.getString("mime", "application/octet-stream");
        if (data == null || data.isEmpty()) { call.reject("No file data"); return; }
        try {
            String clean = name.replaceAll("[\\\\/:*?\"<>|]", "_");
            File dir = new File(getContext().getCacheDir(), "exports");
            if (!dir.exists()) dir.mkdirs();
            File f = new File(dir, clean);
            try (FileOutputStream out = new FileOutputStream(f)) {
                out.write(Base64.decode(data, Base64.DEFAULT));
            }
            Uri uri = FileProvider.getUriForFile(getContext(), getContext().getPackageName() + ".fileprovider", f);
            Intent send = new Intent(Intent.ACTION_SEND);
            send.setType(mime);
            send.putExtra(Intent.EXTRA_STREAM, uri);
            send.putExtra(Intent.EXTRA_TITLE, clean);
            send.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION);
            Intent chooser = Intent.createChooser(send, call.getString("title", "Export"));
            chooser.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK);
            getActivity().startActivity(chooser);
            call.resolve();
        } catch (Exception e) {
            call.reject("Export failed: " + e.getMessage());
        }
    }
}
