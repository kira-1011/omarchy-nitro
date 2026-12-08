import QtQuick
import Quickshell
import Quickshell.Io
import qs.Ui
import qs.Commons
import qs.Commons as Commons

// A panel for the Acer Nitro AN515-58 in the spirit of NitroSense: how hot it
// is, how fast its two fans turn, its performance mode, and who drives the
// fans.
//
// The readings and the performance modes come from the kernel's own acer-wmi
// driver, and the GPU's from NVIDIA's, asked only while the card is awake. Fan control beyond that is nbfc's: the laptop drives its fans itself
// unless nbfc's service is running, so "Laptop" stops the service and the
// other three start it. Stopping and starting it are the only things here that
// ask for the password.
Panel {
  id: root
  moduleName: "kira.nitro"
  ipcTarget: "kira.nitro"

  // What status.sh last read.
  property var reading: ({})
  // The fans' top speed, which the bars are drawn against.
  readonly property int topSpeed: 7317
  // The speed the slider is at, kept while it is being dragged.
  property int customSpeed: 50
  property bool sliderHeld: false
  // How wide the row of five mode buttons wants to be. The buttons keep
  // their natural width, so the panel widens to fit them.
  property real modesWidth: 0

  readonly property string home: Quickshell.env("HOME")
  readonly property string statusScript: home + "/.config/omarchy/plugins/kira.nitro/status.sh"
  readonly property string fanMode: reading.fanMode || "laptop"
  // Whether every one of the kernel's performance modes can be set from here.
  readonly property bool allModes: reading.platformWritable === true && (reading.platformChoices || []).length > 0
  readonly property var modeNames: ({ "low-power": "Eco", "quiet": "Quiet", "balanced": "Balanced", "balanced-performance": "Performance", "performance": "Turbo" })
  readonly property var modeOptions: (reading.platformChoices || []).map(function(choice) {
    return { value: choice, label: root.modeNames[choice] || choice }
  })
  readonly property color dim: Qt.darker(Commons.Color.popups.text, 1.5)

  // The processor's temperature, shown beside the bar icon. It is read from
  // the kernel's file every few seconds rather than by status.sh, which is
  // only run while the panel is open.
  property string temperatureFile: ""
  property int barTemp: 0
  // Hot from hotAt up, and until it has cooled a few degrees below, so the
  // colour does not flicker at the line.
  readonly property int hotAt: 85
  readonly property int coolAt: 80
  property bool hot: false
  readonly property real openPanelIndicatorWidth: button.labelText !== "" ? button.paintedContentWidth : 0

  onBarTempChanged: {
    if (barTemp >= hotAt) hot = true
    else if (barTemp < coolAt) hot = false
  }

  function refresh() {
    if (!statusProc.running) statusProc.running = true
  }

  // Runs a command and reads the state again once it has had time to land.
  function run(command) {
    Util.execDetached(command)
    settle.restart()
  }

  // nbfc's service, started through systemd when it is not up. systemctl asks
  // for the password itself.
  readonly property string serviceUp: "{ pgrep -x nbfc_service >/dev/null || systemctl start nbfc_service; } && sleep 0.4 && "

  function setFanMode(mode) {
    if (mode === "laptop") {
      // A service started by hand is not systemd's to stop, so nbfc is asked too.
      root.run("systemctl stop nbfc_service 2>/dev/null; pgrep -x nbfc_service >/dev/null && pkexec nbfc stop")
    } else if (mode === "curve") {
      root.run(root.serviceUp + "nbfc set -a")
    } else if (mode === "max") {
      root.run(root.serviceUp + "nbfc set -s 100")
    } else if (mode === "custom") {
      root.run(root.serviceUp + "nbfc set -s " + root.customSpeed)
    }
  }

  Process {
    id: statusProc
    command: ["bash", root.statusScript]
    stdout: StdioCollector {
      onStreamFinished: {
        try {
          var next = JSON.parse(text)
          root.reading = next
          if (next.fanMode === "custom" && !root.sliderHeld) root.customSpeed = next.fanTarget
        } catch (error) {}
      }
    }
  }

  // Which hwmon the processor's sensor is differs from boot to boot.
  Process {
    running: true
    command: ["bash", "-c", "for f in /sys/devices/platform/coretemp.0/hwmon/hwmon*/temp1_input; do [[ -r $f ]] && echo \"$f\" && break; done"]
    stdout: StdioCollector {
      onStreamFinished: root.temperatureFile = text.trim()
    }
  }

  FileView {
    id: temperature
    path: root.temperatureFile
    blockLoading: true
    printErrors: false
    onLoaded: {
      var value = parseInt(text(), 10)
      if (!isNaN(value)) root.barTemp = Math.round(value / 1000)
    }
  }

  Timer {
    interval: 3000
    repeat: true
    running: root.temperatureFile !== ""
    onTriggered: temperature.reload()
  }

  // Read while the panel is open, and once just after anything is changed.
  Timer {
    interval: 2000
    repeat: true
    running: root.opened
    triggeredOnStart: true
    onTriggered: root.refresh()
  }

  Timer {
    id: settle
    interval: 1200
    onTriggered: root.refresh()
  }

  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  BarIconButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: "󰈐"
    labelText: root.barTemp > 0 && !vertical ? root.barTemp + "°" : ""
    foreground: root.hot ? activeColor : (root.bar ? root.bar.barForeground : Commons.Color.foreground)
    onPressed: function(b) { root.toggle() }
  }

  KeyboardPanel {
    id: panel
    anchorItem: button
    owner: root
    bar: root.bar
    open: root.opened
    focusTarget: panel.loadedContent
    contentWidth: panel.fittedContentWidth(Math.max(Style.space(360),
      root.allModes ? Math.ceil(root.modesWidth) + panel.padding * 2 + Border.left(panel.borderSpec) + Border.right(panel.borderSpec) : 0))
    contentHeight: panel.fittedContentHeight(panel.loadedContentHeight, Style.space(560))

    content: PanelKeyCatcher {
      implicitHeight: column.implicitHeight
      anchors.fill: parent
      onCloseRequested: root.close()

      Column {
        id: column
        width: parent.width
        spacing: Style.spacing.md

        Text {
          textFormat: Text.PlainText
          text: "Nitro AN515-58"
          color: Commons.Color.popups.text
          font.family: Style.font.family
          font.pixelSize: Style.font.title
        }

        // Temperatures, side by side.
        Row {
          width: parent.width
          spacing: Style.spacing.md

          Repeater {
            id: temperatures
            // The GPU has no reading while it sleeps, and is not woken for one.
            model: [["CPU", root.reading.cpuTemp, ""], ["System", root.reading.systemTemp, ""],
              ["GPU", root.reading.gpuAwake ? root.reading.gpuTemp : 0, root.reading.gpuAwake ? "" : "asleep"]]

            delegate: Column {
              required property var modelData

              width: (column.width - Style.spacing.md * (temperatures.count - 1)) / temperatures.count
              spacing: Style.spacing.xxs

              Text {
                textFormat: Text.PlainText
                text: modelData[0]
                color: root.dim
                font.family: Style.font.family
                font.pixelSize: Style.font.caption
              }

              Text {
                textFormat: Text.PlainText
                text: modelData[1] > 0 ? modelData[1] + " °C" : (modelData[2] || "—")
                color: modelData[1] > 0 ? Commons.Color.popups.text : root.dim
                font.family: Style.font.family
                font.pixelSize: Style.font.display
              }
            }
          }
        }

        // The two fans: how fast each turns, and that against its top speed.
        Repeater {
          model: [["CPU fan", root.reading.fanCpu], ["GPU fan", root.reading.fanGpu]]

          delegate: Column {
            required property var modelData

            readonly property int speed: modelData[1] || 0

            width: column.width
            spacing: Style.spacing.xs

            Item {
              width: parent.width
              height: fanName.implicitHeight

              Text {
                id: fanName
                textFormat: Text.PlainText
                text: modelData[0]
                color: Commons.Color.popups.text
                font.family: Style.font.family
                font.pixelSize: Style.font.body
              }

              Text {
                anchors.right: parent.right
                textFormat: Text.PlainText
                text: speed > 0 ? Commons.I18n.formatNumber(speed, 0) + " rpm" : "stopped"
                color: root.dim
                font.family: Style.font.family
                font.pixelSize: Style.font.body
              }
            }

            Rectangle {
              width: parent.width
              height: Math.max(4, Style.space(4))
              radius: height / 2
              color: Style.hoverFill

              Rectangle {
                width: parent.width * Math.max(0, Math.min(1, speed / root.topSpeed))
                height: parent.height
                radius: parent.radius
                color: Commons.Color.accent

                Behavior on width { NumberAnimation { duration: Style.duration(180); easing.type: Easing.OutCubic } }
              }
            }
          }
        }

        PanelSeparator { width: parent.width }

        PanelSectionHeader { text: "Performance mode" }

        // The kernel has five modes. All of them are offered once this user
        // may set them (tools/allow-all-modes.sh), named as Acer names them;
        // until then, the three that powerprofilesctl reaches.
        ButtonGroup {
          visible: root.allModes
          width: parent.width
          options: root.modeOptions
          value: root.reading.platform || ""
          onImplicitWidthChanged: root.modesWidth = implicitWidth
          Component.onCompleted: root.modesWidth = implicitWidth
          // The mode file sets the laptop's power limits and fan curve, not
          // how eagerly the processor speeds up; that is powerprofilesctl's,
          // so its nearest profile is set first, and the mode after it,
          // since powerprofilesctl writes a mode of its own.
          onChanged: function(value) {
            if (!/^[a-z-]+$/.test(value)) return
            var pace = { "low-power": "power-saver", "quiet": "power-saver", "balanced": "balanced",
                         "balanced-performance": "performance", "performance": "performance" }[value]
            root.run((pace ? "powerprofilesctl set " + pace + "; " : "")
              + "echo " + value + " > /sys/firmware/acpi/platform_profile")
          }
        }

        ButtonGroup {
          visible: !root.allModes
          width: parent.width
          options: [
            { value: "power-saver", label: "Quiet" },
            { value: "balanced", label: "Balanced" },
            { value: "performance", label: "Performance" }
          ]
          value: root.reading.profile || ""
          onChanged: function(value) { root.run("powerprofilesctl set " + Util.shellQuote(value)) }
        }

        Text {
          visible: !root.allModes && (root.reading.platformChoices || []).length > 3
          width: parent.width
          wrapMode: Text.WordWrap
          textFormat: Text.PlainText
          text: "The laptop has " + (root.reading.platformChoices || []).length + " modes. Run tools/allow-all-modes.sh once to set any of them from here."
          color: root.dim
          font.family: Style.font.family
          font.pixelSize: Style.font.caption
        }

        PanelSeparator { width: parent.width }

        PanelSectionHeader { text: "Fans" }

        ButtonGroup {
          visible: root.reading.nbfc === true
          width: parent.width
          options: [
            { value: "laptop", label: "Laptop" },
            { value: "curve", label: "Curve" },
            { value: "max", label: "Max" },
            { value: "custom", label: "Custom" }
          ]
          value: root.fanMode
          onChanged: function(value) { root.setFanMode(value) }
        }

        // The speed asked for in Custom. The fans settle some way above a low
        // figure: the laptop keeps them turning.
        Column {
          visible: root.reading.nbfc === true && root.fanMode === "custom"
          width: parent.width
          spacing: Style.spacing.xs

          Text {
            textFormat: Text.PlainText
            text: "Speed asked for: " + root.customSpeed + "%"
            color: root.dim
            font.family: Style.font.family
            font.pixelSize: Style.font.caption
          }

          PanelSlider {
            id: slider
            width: parent.width
            bar: root.bar
            minimum: 5
            maximum: 100
            step: 5
            integer: true
            value: root.customSpeed
            onDraggingChanged: root.sliderHeld = dragging
            onMoved: function(value) { root.customSpeed = Math.round(value) }
            onReleased: function(value) {
              root.customSpeed = Math.round(value)
              root.run("nbfc set -s " + root.customSpeed)
            }
          }
        }

        Text {
          width: parent.width
          wrapMode: Text.WordWrap
          textFormat: Text.PlainText
          text: root.reading.nbfc !== true ? "Install nbfc-linux to set the fans from here. The laptop is driving them itself."
            : root.fanMode === "laptop" ? "The laptop is driving the fans itself. This is the quietest at idle."
            : root.fanMode === "curve" ? "Following nbfc's temperature curve."
            : root.fanMode === "max" ? "Both fans at full speed."
            : "Held at the speed asked for, whatever the temperature."
          color: root.dim
          font.family: Style.font.family
          font.pixelSize: Style.font.caption
        }
      }
    }
  }
}
