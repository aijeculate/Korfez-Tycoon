// Adjusts the Android project Capacitor generates (app/android) for a game:
// full screen with the system bars hidden (a swipe brings them back), kept clear of a notch or camera hole,
// screen kept on while playing, and a version number that rises with every build so updates install over the old app.
// usage: node patch-android.mjs <build number>
import { readFileSync, writeFileSync, readdirSync, statSync } from "node:fs";
import { join } from "node:path";

const RUN = +(process.argv[2] || 1);
const find = (dir, name) => { for (const f of readdirSync(dir)) { const p = join(dir, f); if (statSync(p).isDirectory()) { const r = find(p, name); if (r) return r; } else if (f === name) return p; } return null; };

const act = find("android/app/src/main/java", "MainActivity.java"); if (!act) throw new Error("MainActivity.java not found");
const pkg = /package ([\w.]+);/.exec(readFileSync(act, "utf8"))[1];
writeFileSync(act, `package ${pkg};

import android.graphics.Color;
import android.os.Build;
import android.os.Bundle;
import android.view.View;
import android.view.ViewGroup;
import android.view.WindowManager;
import android.webkit.WebView;
import androidx.core.graphics.Insets;
import androidx.core.view.ViewCompat;
import androidx.core.view.WindowCompat;
import androidx.core.view.WindowInsetsCompat;
import androidx.core.view.WindowInsetsControllerCompat;
import com.getcapacitor.BridgeActivity;

public class MainActivity extends BridgeActivity {
  @Override
  public void onCreate(Bundle savedInstanceState) {
    super.onCreate(savedInstanceState);
    getWindow().addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON);   // no dimming in the middle of a game
    // system bars float over the game when they peek in: see-through, no grey scrim behind them
    getWindow().setStatusBarColor(Color.TRANSPARENT);
    getWindow().setNavigationBarColor(Color.TRANSPARENT);
    if (Build.VERSION.SDK_INT >= 29) { getWindow().setNavigationBarContrastEnforced(false); getWindow().setStatusBarContrastEnforced(false); }
    WebView web = getBridge().getWebView();
    // the game never moves or shrinks when bars appear: only a notch or camera hole is kept clear, and that never changes
    ViewCompat.setOnApplyWindowInsetsListener(web, (v, insets) -> {
      Insets c = insets.getInsetsIgnoringVisibility(WindowInsetsCompat.Type.displayCutout());
      v.setPadding(c.left, c.top, c.right, c.bottom);
      ViewGroup.LayoutParams lp = v.getLayoutParams();
      if (lp instanceof ViewGroup.MarginLayoutParams) { ViewGroup.MarginLayoutParams m = (ViewGroup.MarginLayoutParams) lp; if (m.leftMargin != 0 || m.topMargin != 0 || m.rightMargin != 0 || m.bottomMargin != 0) { m.setMargins(0, 0, 0, 0); v.setLayoutParams(m); } }
      return WindowInsetsCompat.CONSUMED;
    });
    // no web-page habits: no stretch at the edges, no text selection or menu on a long press, no zooming the whole page
    web.setOverScrollMode(View.OVER_SCROLL_NEVER);
    web.setLongClickable(false);
    web.setOnLongClickListener(v -> true);
    web.setHapticFeedbackEnabled(false);
    web.getSettings().setSupportZoom(false);
    web.getSettings().setBuiltInZoomControls(false);
    web.getSettings().setTextZoom(100);   // the phone's font-size setting doesn't stretch the game's layout
    hideBars();
  }

  @Override
  public void onWindowFocusChanged(boolean hasFocus) {
    super.onWindowFocusChanged(hasFocus);
    if (hasFocus) hideBars();
  }

  private void hideBars() {   // full screen; a swipe from the edge shows the bars for a moment
    WindowCompat.setDecorFitsSystemWindows(getWindow(), false);
    WindowInsetsControllerCompat c = WindowCompat.getInsetsController(getWindow(), getWindow().getDecorView());
    c.setSystemBarsBehavior(WindowInsetsControllerCompat.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE);
    c.hide(WindowInsetsCompat.Type.systemBars());
  }
}
`);

const gradle = "android/app/build.gradle";
let g = readFileSync(gradle, "utf8");
g = g.replace(/versionCode \d+/, `versionCode ${RUN}`).replace(/versionName "[^"]*"/, `versionName "1.0.${RUN}"`);
writeFileSync(gradle, g);

const man = "android/app/src/main/AndroidManifest.xml";
let m = readFileSync(man, "utf8");
if (!m.includes("android.hardware.gamepad")) m = m.replace("<application", '<uses-feature android:name="android.hardware.gamepad" android:required="false" />\n    <application');
if (!m.includes("android:isGame")) m = m.replace("<application", '<application android:isGame="true" android:appCategory="game"');
writeFileSync(man, m);
console.log("patched", act, "version", RUN);
