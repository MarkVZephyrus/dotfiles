import QtQuick

// A single text pill, equivalent to one Waybar module.
Rectangle {
    id: root

    property string text
    property color textColor: Theme.fg
    property color hoverTextColor: textColor
    property int fontSize: 14
    property real padLeft: 8
    property real padRight: 8
    property real leftRadius: 10
    property real rightRadius: 10
    readonly property bool hovered: mouse.containsMouse

    signal leftClicked()
    signal rightClicked()
    signal middleClicked()
    signal scrollUp()
    signal scrollDown()

    implicitHeight: Theme.pillHeight
    implicitWidth: label.implicitWidth + padLeft + padRight

    color: Qt.alpha(Theme.bg, 0.7)
    topLeftRadius: leftRadius
    bottomLeftRadius: leftRadius
    topRightRadius: rightRadius
    bottomRightRadius: rightRadius

    Behavior on color { ColorAnimation { duration: 300 } }

    Text {
        id: label
        x: root.padLeft
        anchors.verticalCenter: parent.verticalCenter
        text: root.text
        textFormat: Text.PlainText
        color: root.hovered ? root.hoverTextColor : root.textColor
        font.family: Theme.font
        font.pixelSize: root.fontSize
        Behavior on color { ColorAnimation { duration: 300 } }
    }

    MouseArea {
        id: mouse
        anchors.fill: parent
        hoverEnabled: true
        acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
        onClicked: m => {
            if (m.button === Qt.LeftButton) root.leftClicked();
            else if (m.button === Qt.RightButton) root.rightClicked();
            else root.middleClicked();
        }
        onWheel: w => {
            if (w.angleDelta.y > 0) root.scrollUp();
            else if (w.angleDelta.y < 0) root.scrollDown();
        }
    }
}
