// Recreate the KDE Plasma panel layout:
//   - a floating full-width top bar with the main widgets
//   - a floating centered bottom dock containing only Icon Tasks
//
// This only touches panels; desktop widgets, icons and wallpapers stay intact.
// Run through `org.kde.PlasmaShell.evaluateScript` in the active Plasma session.

var existingPanels = panels();
for (var i = 0; i < existingPanels.length; i++) {
    existingPanels[i].remove();
}

// --- top bar ---------------------------------------------------------------
var top = new Panel;
top.location = "top";
top.height = 30;
top.lengthMode = "fill";
top.alignment = "center";
top.hiding = "dodgewindows";
top.floating = true;
top.floatingApplets = false;
top.opacity = "adaptive";

var kickoff = top.addWidget("org.kde.plasma.kickoff");
kickoff.currentConfigGroup = ["Shortcuts"];
kickoff.writeConfig("global", "Alt+F1");
kickoff.currentConfigGroup = ["General"];
kickoff.writeConfig("icon", "org.cachyos.hello");

top.addWidget("org.kde.plasma.panelspacer");
top.addWidget("org.kde.plasma.systemtray");

var clock = top.addWidget("org.kde.plasma.digitalclock");
clock.currentConfigGroup = ["Appearance"];
clock.writeConfig("use24hFormat", "2");
clock.writeConfig("displayTimezoneFormat", "UTCOffset");

top.addWidget("org.kde.plasma.showdesktop");

// --- bottom dock -----------------------------------------------------------
var dock = new Panel;
dock.location = "bottom";
dock.height = 36;
dock.lengthMode = "fit";
dock.alignment = "center";
dock.hiding = "dodgewindows";
dock.floating = true;
dock.floatingApplets = false;
dock.opacity = "adaptive";

var tasks = dock.addWidget("org.kde.plasma.icontasks");
tasks.currentConfigGroup = ["General"];
tasks.writeConfig("launchers", [
    "preferred://filemanager",
    "applications:waterfox.desktop",
    "applications:org.mozilla.Thunderbird.desktop",
    "applications:app.fluxer.FluxerDesktop.desktop",
    "applications:zapfast.desktop",
    "applications:obsidian.desktop",
    "applications:discord.desktop",
    "applications:signal.desktop",
    "applications:ai-elementlabs.lmbionic.desktop",
    "applications:Alacritty.desktop",
    "applications:dev.zed.Zed.desktop",
    "applications:unsloth-studio.desktop",
    "applications:ai.opencode.desktop.desktop"
]);

print("plasma-layout: panels recreated");
