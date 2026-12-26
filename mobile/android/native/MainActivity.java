// The native part of the Waad Android app. build.sh copies it over the one Capacitor generates; the page side is app/src/shell.js.
package {{PACKAGE_ID}};

import android.content.res.Configuration;
import android.graphics.Color;
import android.os.Build;
import android.os.Bundle;
import android.view.View;
import android.view.Window;
import android.view.WindowManager;
import android.webkit.WebView;
import androidx.core.graphics.Insets;
import androidx.core.view.ViewCompat;
import androidx.core.view.WindowCompat;
import androidx.core.view.WindowInsetsCompat;
import androidx.core.view.WindowInsetsControllerCompat;
import com.getcapacitor.BridgeActivity;
import com.getcapacitor.WebViewListener;

public class MainActivity extends BridgeActivity {
    static final int NAVY = 0xFF131B2E;    // the logo screen and the no-connection page (mobile/ios/www/index.html)
    static final int DARK = 0xFF131B29;    // the system's own page colours (--bg in app/src/style.css)
    static final int LIGHT = 0xFFF5F7FB;
    private int colour = NAVY;

    @Override
    public void onCreate(Bundle savedInstanceState) {
        registerPlugin(WaadShellPlugin.class);
        // the no-connection page is the app's own and always navy, whatever theme the system had before it
        bridgeBuilder.addWebViewListener(new WebViewListener() {
            @Override public void onPageStarted(WebView web) { ownPage(web); }
            @Override public void onPageLoaded(WebView web) { ownPage(web); }
        });
        super.onCreate(savedInstanceState);
        edges();
        paint(NAVY);
    }

    @Override
    public void onConfigurationChanged(Configuration c) {
        super.onConfigurationChanged(c);   // rotation, or the phone's own theme: AppCompat may set its theme again
        paint(colour);
    }

    private void ownPage(WebView web) {
        String url = web.getUrl(), own = getBridge() == null ? null : getBridge().getErrorUrl();
        if (url != null && own != null && url.startsWith(own)) paint(NAVY);
    }

    // From Android 15 every app is drawn under the clock and the buttons; older phones are set to do the same, so there is one case only.
    // The strips are the padding of the view that holds the page, in the colour given to paint(); the keyboard takes its room the same way.
    // Capacitor's own margins are off (prepare.py). ADJUST_RESIZE: otherwise Android slides the whole window when a field has the focus,
    // which leaves a black strip at the top.
    @SuppressWarnings("deprecation")
    private void edges() {
        Window w = getWindow();
        w.setSoftInputMode(WindowManager.LayoutParams.SOFT_INPUT_ADJUST_RESIZE);
        WindowCompat.setDecorFitsSystemWindows(w, false);
        w.setStatusBarColor(Color.TRANSPARENT);
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) { w.setStatusBarContrastEnforced(false); w.setNavigationBarContrastEnforced(false); }
        ViewCompat.setOnApplyWindowInsetsListener(findViewById(android.R.id.content), (v, all) -> {
            Insets i = all.getInsets(WindowInsetsCompat.Type.systemBars() | WindowInsetsCompat.Type.displayCutout() | WindowInsetsCompat.Type.ime());
            v.setPadding(i.left, i.top, i.right, i.bottom);
            return WindowInsetsCompat.CONSUMED;   // the page must not leave the same room again
        });
    }

    // the strips and their icons always change together: light icons on a dark colour, dark ones on a light colour
    @SuppressWarnings("deprecation")
    void paint(int c) {
        colour = c;
        boolean dark = c != LIGHT;
        Window w = getWindow();
        View decor = w.getDecorView(), content = findViewById(android.R.id.content);
        decor.setBackgroundColor(c);
        if (content != null) content.setBackgroundColor(c);
        // before Android 8 the buttons at the bottom are always white, so their strip stays dark
        w.setNavigationBarColor(!dark && Build.VERSION.SDK_INT < Build.VERSION_CODES.O ? NAVY : Color.TRANSPARENT);
        WindowInsetsControllerCompat bars = WindowCompat.getInsetsController(w, decor);
        bars.setAppearanceLightStatusBars(!dark);
        bars.setAppearanceLightNavigationBars(!dark);
    }
}
