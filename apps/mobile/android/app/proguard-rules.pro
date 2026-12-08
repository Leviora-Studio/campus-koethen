# Campi Anhalt App · AGPL-3.0-only
# Copyright © 2026 Leviora Studio and Jona Loreen Sommer

# Strip debug/info/warning native Android logs from release builds (AGENTS.md §3).
-assumenosideeffects class android.util.Log {
    public static int v(...);
    public static int d(...);
    public static int i(...);
    public static int w(...);
}
