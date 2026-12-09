# Campi Anhalt App · AGPL-3.0-only
# Copyright © 2026 Leviora Studio and Jona Loreen Sommer

# Strip native Android logs of every level from release builds (AGENTS.md §3).
# Errors too: a plugin's Log.e carries the same request details its Log.d does.
-assumenosideeffects class android.util.Log {
    public static int v(...);
    public static int d(...);
    public static int i(...);
    public static int w(...);
    public static int e(...);
    public static int wtf(...);
}
