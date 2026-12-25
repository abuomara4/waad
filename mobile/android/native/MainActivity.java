// The native part of the Waad Android app. build.sh copies it over the one Capacitor generates; the page side is app/src/shell.js.
package {{PACKAGE_ID}};

import android.os.Bundle;
import com.getcapacitor.BridgeActivity;

public class MainActivity extends BridgeActivity {
    @Override
    public void onCreate(Bundle savedInstanceState) {
        registerPlugin(WaadShellPlugin.class);
        super.onCreate(savedInstanceState);
    }
}
