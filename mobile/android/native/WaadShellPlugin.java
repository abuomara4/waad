// What a web view cannot do alone: save or show a file, print, open a page outside the app, colour the status bar.
// The same four methods as mobile/ios/native/AppDelegate.swift.
package {{PACKAGE_ID}};

import android.content.ActivityNotFoundException;
import android.content.ContentResolver;
import android.content.ContentValues;
import android.content.Context;
import android.content.Intent;
import android.content.pm.PackageManager;
import android.content.pm.ResolveInfo;
import android.net.Uri;
import android.os.Build;
import android.os.Bundle;
import android.os.CancellationSignal;
import android.os.Environment;
import android.os.ParcelFileDescriptor;
import android.print.PageRange;
import android.print.PrintAttributes;
import android.print.PrintDocumentAdapter;
import android.print.PrintManager;
import android.provider.MediaStore;
import android.util.Base64;
import android.view.Window;
import android.webkit.MimeTypeMap;
import android.webkit.WebView;
import androidx.core.content.FileProvider;
import androidx.core.view.WindowCompat;
import com.getcapacitor.JSObject;
import com.getcapacitor.Plugin;
import com.getcapacitor.PluginCall;
import com.getcapacitor.PluginMethod;
import com.getcapacitor.annotation.CapacitorPlugin;
import java.io.File;
import java.io.FileOutputStream;
import java.io.OutputStream;

@CapacitorPlugin(name = "WaadShell")
public class WaadShellPlugin extends Plugin {

    // the last file shown (a payslip, say) goes when the app starts again
    @Override
    public void load() { clear(); }
    private File folder() { return new File(getContext().getCacheDir(), "waad-files"); }
    private void clear() { File[] old = folder().listFiles(); if (old != null) for (File f : old) f.delete(); }

    // { name, data (base64), show }: show = open it in the phone's viewer; otherwise save it in Downloads (Android 10+) or offer to share it
    @PluginMethod
    public void file(PluginCall call) {
        String b64 = call.getString("data");
        if (b64 == null) { call.reject("no data"); return; }
        try {
            byte[] data = Base64.decode(b64, Base64.DEFAULT);
            String name = new File(call.getString("name", "waad")).getName();
            if (name.isEmpty() || name.equals(".") || name.equals("..")) name = "waad";
            int dot = name.lastIndexOf('.');
            String mime = dot < 0 ? null : MimeTypeMap.getSingleton().getMimeTypeFromExtension(name.substring(dot + 1).toLowerCase(java.util.Locale.ROOT));
            if (mime == null) mime = "application/octet-stream";
            boolean show = Boolean.TRUE.equals(call.getBoolean("show", false));
            JSObject r = new JSObject();
            r.put("done", true);
            if (!show && Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                ContentResolver cr = getContext().getContentResolver();
                ContentValues v = new ContentValues();
                v.put(MediaStore.MediaColumns.DISPLAY_NAME, name);
                v.put(MediaStore.MediaColumns.MIME_TYPE, mime);
                v.put(MediaStore.MediaColumns.RELATIVE_PATH, Environment.DIRECTORY_DOWNLOADS);
                v.put(MediaStore.MediaColumns.IS_PENDING, 1);
                Uri u = cr.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, v);
                if (u == null) { call.reject("not saved"); return; }
                try (OutputStream out = cr.openOutputStream(u)) {
                    if (out == null) throw new java.io.IOException("not saved");
                    out.write(data);
                } catch (Exception e) { cr.delete(u, null, null); throw e; }
                v.clear();
                v.put(MediaStore.MediaColumns.IS_PENDING, 0);
                cr.update(u, v, null, null);
                r.put("saved", "downloads");
                call.resolve(r);
                return;
            }
            File dir = folder();
            clear();   // one file at a time: salaries do not stay in the app's folder
            dir.mkdirs();
            File f = new File(dir, name);
            try (FileOutputStream out = new FileOutputStream(f)) { out.write(data); }
            Uri u = FileProvider.getUriForFile(getContext(), getContext().getPackageName() + ".fileprovider", f);
            if (show) {
                Intent view = new Intent(Intent.ACTION_VIEW).setDataAndType(u, mime).addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION);
                try { getActivity().startActivity(view); call.resolve(r); return; } catch (ActivityNotFoundException e) { /* no viewer: share it */ }
            }
            Intent send = new Intent(Intent.ACTION_SEND).setType(mime).putExtra(Intent.EXTRA_STREAM, u).addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION);
            send.setClipData(android.content.ClipData.newRawUri(name, u));
            getActivity().startActivity(Intent.createChooser(send, name));
            call.resolve(r);
        } catch (Exception e) {
            call.reject(e.getMessage() == null ? "not saved" : e.getMessage());
        }
    }

    // the page as it prints; answers when Android has finished with it (the page keeps its print layout until then)
    @PluginMethod
    public void print(PluginCall call) {
        final String name = call.getString("name", "Waad");
        final boolean landscape = Boolean.TRUE.equals(call.getBoolean("landscape", false));
        getActivity().runOnUiThread(() -> {
            try {
                WebView web = getBridge().getWebView();
                final PrintDocumentAdapter a = web.createPrintDocumentAdapter(name);
                PrintDocumentAdapter w = new PrintDocumentAdapter() {
                    @Override public void onStart() { a.onStart(); }
                    @Override public void onLayout(PrintAttributes o, PrintAttributes n, CancellationSignal s, LayoutResultCallback c, Bundle b) { a.onLayout(o, n, s, c, b); }
                    @Override public void onWrite(PageRange[] p, ParcelFileDescriptor d, CancellationSignal s, WriteResultCallback c) { a.onWrite(p, d, s, c); }
                    @Override public void onFinish() { a.onFinish(); JSObject r = new JSObject(); r.put("done", true); call.resolve(r); }
                };
                PrintManager pm = (PrintManager) getActivity().getSystemService(Context.PRINT_SERVICE);
                PrintAttributes.MediaSize size = landscape ? PrintAttributes.MediaSize.ISO_A4.asLandscape() : PrintAttributes.MediaSize.ISO_A4;
                pm.print(name, w, new PrintAttributes.Builder().setMediaSize(size).build());
            } catch (Exception e) { call.reject("no printing"); }
        });
    }

    @PluginMethod
    public void openOutside(PluginCall call) {
        String url = call.getString("url", "");
        if (!url.startsWith("https://")) { call.reject("https only"); return; }
        // the browser by name: a link of the system's own address would otherwise open this app again
        Intent go = new Intent(Intent.ACTION_VIEW, Uri.parse(url)).addCategory(Intent.CATEGORY_BROWSABLE);
        ResolveInfo b = getContext().getPackageManager().resolveActivity(new Intent(Intent.ACTION_VIEW, Uri.parse("https://example.com")).addCategory(Intent.CATEGORY_BROWSABLE), PackageManager.MATCH_DEFAULT_ONLY);
        if (b != null && !"android".equals(b.activityInfo.packageName)) go.setPackage(b.activityInfo.packageName);
        else go = Intent.makeMainSelectorActivity(Intent.ACTION_MAIN, Intent.CATEGORY_APP_BROWSER).setData(Uri.parse(url));
        try { getActivity().startActivity(go); call.resolve(); } catch (ActivityNotFoundException e) { call.reject("not opened"); }
    }

    // light clock and icons on the dark theme, dark ones on the light theme; the strip behind them takes the page's colour
    @PluginMethod
    public void bar(PluginCall call) {
        final boolean dark = Boolean.TRUE.equals(call.getBoolean("dark", true));
        getActivity().runOnUiThread(() -> {
            Window w = getActivity().getWindow();
            WindowCompat.getInsetsController(w, w.getDecorView()).setAppearanceLightStatusBars(!dark);
            WindowCompat.getInsetsController(w, w.getDecorView()).setAppearanceLightNavigationBars(!dark);
            w.getDecorView().setBackgroundColor(dark ? 0xFF131B29 : 0xFFF5F7FB);
            call.resolve();
        });
    }
}
