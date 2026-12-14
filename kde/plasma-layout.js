// Recreate the KDE Plasma panel layout:
//   - a floating full-width top bar with the main widgets
//   - a floating centered bottom dock containing only Icon Tasks
//
// This only touches panels; desktop widgets, icons and wallpapers stay intact.
// Run through `org.kde.PlasmaShell.evaluateScript` in the active Plasma session.

var replaceFavorites = __REPLACE_FAVORITES__;
var defaultLaunchers = [
    "applications:org.kde.dolphin.desktop",
    "applications:waterfox.desktop",
    "applications:org.mozilla.Thunderbird.desktop",
    "applications:Alacritty.desktop"
];
var preservedLaunchers = null;

var existingPanels = panels();
if (!replaceFavorites) {
    for (var i = 0; i < existingPanels.length; i++) {
        var existingWidgets = existingPanels[i].widgets();
        for (var j = 0; j < existingWidgets.length; j++) {
            if (existingWidgets[j].type !== "org.kde.plasma.icontasks") {
                continue;
            }
            existingWidgets[j].currentConfigGroup = ["General"];
            if (existingWidgets[j].configKeys.indexOf("launchers") !== -1) {
                var currentLaunchers = existingWidgets[j].readConfig("launchers");
                if (typeof currentLaunchers === "string") {
                    preservedLaunchers = currentLaunchers.length > 0
                        ? currentLaunchers.split(",")
                        : [];
                } else if (currentLaunchers !== null && currentLaunchers !== undefined) {
                    preservedLaunchers = currentLaunchers;
                }
            }
        }
    }
}

for (var k = 0; k < existingPanels.length; k++) {
    existingPanels[k].remove();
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
if (preservedLaunchers !== null) {
    tasks.writeConfig("launchers", preservedLaunchers);
    print("plasma-layout: panels recreated (dock favourites preserved)");
} else {
    tasks.writeConfig("launchers", defaultLaunchers);
    print("plasma-layout: panels recreated (dock favourites set to defaults)");
}
