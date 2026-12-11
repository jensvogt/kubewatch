import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import "../components"

// The preferences, in the same file as always (~/.kubewatch/kubewatch.json) - which until now had to
// be edited by hand for the OneLogin settings. Every field is saved as soon as it is left.
Item {
    id: root

    component SettingRow: Item {
        id: settingRow
        property string label: ""
        property string hint: ""
        default property alias control: holder.data
        width: parent ? parent.width : 600
        height: Math.max(labelColumn.implicitHeight, holder.childrenRect.height)

        Column {
            id: labelColumn
            width: 280
            anchors.verticalCenter: parent.verticalCenter
            spacing: 2
            Text { text: settingRow.label; color: "#c4c9d1"; font.pixelSize: 13 }
            Text {
                visible: settingRow.hint.length > 0
                width: parent.width
                text: settingRow.hint
                color: "#6b7280"
                font.pixelSize: 11
                wrapMode: Text.WordWrap
            }
        }
        Item {
            id: holder
            anchors.left: labelColumn.right
            anchors.leftMargin: 24
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            height: childrenRect.height
        }
    }

    component SettingField: TextField {
        width: Math.min(parent ? parent.width : 420, 420)
        selectByMouse: true
        Material.theme: Material.Dark
        Material.accent: "#4f8cff"
    }

    ScrollView {
        anchors.fill: parent
        anchors.margins: 28
        contentWidth: availableWidth
        clip: true

        Column {
            width: parent.width
            spacing: 20

            Breadcrumb { width: parent.width }

            SectionHeader {
                width: parent.width
                title: "Settings"
                subtitle: "Saved to " + appSettings.configFilePath
            }

            Card {
                title: "Cluster access"

                SettingRow {
                    label: "Kubeconfig"
                    hint: "Every context in this file is offered in the context picker."
                    DetailField { width: parent.width; label: ""; value: kube.kubeconfig; copyable: true }
                }
                SettingRow {
                    label: "Contexts"
                    DetailField { width: parent.width; label: ""; value: kube.contexts.length + " found · current: " + (kube.currentContext || "—") }
                }
            }

            Card {
                title: "OneLogin"
                subtitle: "The OneLogin API credentials and AWS-connector apps used to sign in. A context whose name contains "
                          + "\"prod\" signs in through the prod app, every other one through the int app."

                SettingRow {
                    label: "Subdomain"
                    hint: "The part before .onelogin.com"
                    SettingField {
                        text: appSettings.oneLoginSubDomain
                        placeholderText: "mycompany"
                        onEditingFinished: appSettings.oneLoginSubDomain = text.trim()
                    }
                }
                SettingRow {
                    label: "Client ID"
                    SettingField {
                        text: appSettings.oneLoginClientId
                        onEditingFinished: appSettings.oneLoginClientId = text.trim()
                    }
                }
                SettingRow {
                    label: "Client secret"
                    hint: "Stored in the config file in the clear, as before."
                    SettingField {
                        text: appSettings.oneLoginClientSecret
                        echoMode: activeFocus ? TextInput.Normal : TextInput.Password
                        onEditingFinished: appSettings.oneLoginClientSecret = text.trim()
                    }
                }
                SettingRow {
                    label: "MFA device"
                    hint: "Which of the MFA devices OneLogin offers to use: 0 is the first."
                    SpinBox {
                        from: 0
                        to: 20
                        value: appSettings.oneLoginDeviceIndex
                        editable: true
                        Material.theme: Material.Dark
                        Material.accent: "#4f8cff"
                        onValueModified: appSettings.oneLoginDeviceIndex = value
                    }
                }
                SettingRow {
                    label: "App ID (int)"
                    hint: "OneLogin AWS-connector app for non-prod contexts."
                    SettingField {
                        text: appSettings.appIdInt
                        validator: RegularExpressionValidator { regularExpression: /[0-9]{0,15}/ }
                        onEditingFinished: appSettings.appIdInt = text
                    }
                }
                SettingRow {
                    label: "App ID (prod)"
                    hint: "OneLogin AWS-connector app for contexts named \"…prod…\"."
                    SettingField {
                        text: appSettings.appIdProd
                        validator: RegularExpressionValidator { regularExpression: /[0-9]{0,15}/ }
                        onEditingFinished: appSettings.appIdProd = text
                    }
                }
                SettingRow {
                    label: "AWS session duration"
                    hint: "Requested from STS at sign-in, in hours. The role's own maximum may be lower."
                    SpinBox {
                        from: 1
                        to: 12
                        value: Math.round(appSettings.sessionDurationSeconds / 3600)
                        editable: true
                        Material.theme: Material.Dark
                        Material.accent: "#4f8cff"
                        onValueModified: appSettings.sessionDurationSeconds = value * 3600
                    }
                }
            }

            Card {
                title: "Interface"

                SettingRow {
                    label: "Rows per page"
                    SpinBox {
                        from: 5
                        to: 1000
                        stepSize: 5
                        value: appSettings.pageSize
                        editable: true
                        Material.theme: Material.Dark
                        Material.accent: "#4f8cff"
                        onValueModified: appSettings.pageSize = value
                    }
                }
                SettingRow {
                    label: "Auto-refresh interval"
                    hint: "Seconds between refreshes of the overview (and of tables, if enabled below). 0 turns it off."
                    SpinBox {
                        from: 0
                        to: 3600
                        stepSize: 5
                        value: appSettings.autoRefreshSeconds
                        editable: true
                        Material.theme: Material.Dark
                        Material.accent: "#4f8cff"
                        onValueModified: appSettings.autoRefreshSeconds = value
                    }
                }
                SettingRow {
                    label: "Live table updates"
                    hint: "Re-read tables on the interval above. Off by default: rows that move while you read them "
                          + "are easy to click wrongly. F5 and the ⟳ button always refresh."
                    ToggleSwitch {
                        checked: appSettings.liveListUpdates
                        onToggled: (checked) => appSettings.liveListUpdates = checked
                    }
                }
                SettingRow {
                    label: "Show log panel"
                    ToggleSwitch {
                        checked: appSettings.logPanelVisible
                        onToggled: (checked) => appSettings.logPanelVisible = checked
                    }
                }
                SettingRow {
                    label: "Update check"
                    hint: "Hours between checks for a newer release. 0 checks only at start-up."
                    SpinBox {
                        from: 0
                        to: 720
                        value: Math.round(appSettings.updateCheckPeriod / 3600)
                        editable: true
                        Material.theme: Material.Dark
                        Material.accent: "#4f8cff"
                        onValueModified: appSettings.updateCheckPeriod = value * 3600
                    }
                }
            }
        }
    }
}
