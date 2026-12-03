package morningentree.morphe.patches.google.gboard.packagename

import app.morphe.patcher.patch.ResourcePatchContext
import app.morphe.patcher.patch.booleanOption
import app.morphe.patcher.patch.resourcePatch
import app.morphe.patcher.patch.stringOption
import morningentree.morphe.patches.google.gboard.shared.COMPATIBILITY_GBOARD
import morningentree.morphe.util.asElementSequence
import morningentree.morphe.util.get
import morningentree.morphe.util.set
import org.w3c.dom.Document
import org.w3c.dom.NodeList

private const val MANIFEST_NODE = "manifest"
private const val APPLICATION_NODE = "application"
private const val ANDROID_NAME_ATTR = "android:name"
private const val ANDROID_LABEL_ATTR = "android:label"

private fun ResourcePatchContext.androidManifest(
    block: Document.() -> Unit,
): Document = document("AndroidManifest.xml").use { document ->
    document.apply(block)
}

@Suppress("unused")
val changePackageNamePatch = resourcePatch(
    name = "Change package name",
    description = "Installs Gboard as a clone under a different package name, so it installs " +
        "next to the stock Gboard. Dboard defaults this on: most phones ship Gboard preinstalled " +
        "as a system app, which a patched, user-installed APK can't overwrite without root, so " +
        "cloning the package name is what makes a plain sideload actually work out of the box. " +
        "Changing an app's package name can lead to unexpected issues; turn this off only if you " +
        "know your device has no built-in Gboard to collide with (or already removed/disabled " +
        "it). dboard-build.sh's `build`/`release` targets force this on regardless of this " +
        "default, since skipping it there would just fail to install on most devices.",
    default = true,
) {
    compatibleWith(COMPATIBILITY_GBOARD)

    val packageNameOption =
        stringOption(
            key = "packageName",
            default = "d.gboard.himadri",
            values = mapOf("d.gboard.himadri" to "d.gboard.himadri"),
            title = "Package name",
            description = "The package name to install Dboard under. Any value matching " +
                "<segment>.<segment>(.<segment>...) works; the default is a fixed, personal " +
                "package id rather than stock Gboard's own id with a suffix appended, so it " +
                "reads as its own app rather than a variant of Gboard's package.",
            required = true,
        ) { packageName ->
            val packageNamePattern = """^[a-z]\w*(\.[a-z]\w*)+$""".toRegex()
            packageName!!.matches(packageNamePattern)
        }

    val appLabel by stringOption(
        key = "appLabel",
        default = "Dboard",
        values = mapOf("Dboard" to "Dboard"),
        title = "App label",
        description = "The name shown under the icon in your launcher/app drawer and in " +
            "Settings → Apps. Renaming the package alone (above) isn't enough to tell this apart " +
            "from stock Gboard at a glance — both would still show as \"Gboard\" with the same " +
            "icon, only their invisible package id would differ. This overrides that visible " +
            "name; any non-empty text works, \"Dboard\" is just the suggested default. The icon " +
            "itself is unchanged (still Gboard's icon) — only the text label.",
        required = true,
    ) { label -> !label.isNullOrBlank() }

    val updatePermissions by booleanOption(
        key = "updatePermissions",
        default = true,
        title = "Update permissions",
        description = "Update compatibility receiver permissions. Enabling this can fix " +
            "installation errors, but can also break features in certain apps.",
    )

    val updateOtherPermissions by booleanOption(
        key = "updateOtherPermissions",
        default = true,
        title = "Update other permissions",
        description = "Update other permissions declared by the app. Enabling this can fix " +
            "installation errors, but can also break features in certain apps.",
    )

    val updateProviders by booleanOption(
        key = "updateProviders",
        default = true,
        title = "Update content providers",
        description = "Update content provider URI authorities. Enabling this can fix " +
            "installation errors, but can also break features in certain apps.",
    )

    finalize {
        androidManifest {
            val manifest = this[MANIFEST_NODE]
            val packageName = manifest["package"]
            val newPackageName = packageNameOption.value!!

            manifest["package"] = newPackageName

            // A literal string here overrides the @string/app_name resource lookup Gboard's
            // manifest normally points android:label at, so this doesn't need to touch
            // strings.xml (or its many locale variants) to change what shows in the launcher
            // and in Settings → Apps. The icon itself isn't changed by this — same Gboard icon,
            // different text underneath it, which is enough to tell the two apart at a glance.
            this[APPLICATION_NODE][ANDROID_LABEL_ATTR] = appLabel!!

            if (updatePermissions == true || updateOtherPermissions == true) {
                val receiverNotExported = "DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION"

                setOf("permission", "uses-permission")
                    .asSequence()
                    .map(::getElementsByTagName)
                    .flatMap(NodeList::asElementSequence)
                    .filter { element ->
                        val nameAttrValue = element[ANDROID_NAME_ATTR]
                        val isReceiverPermission = updatePermissions == true &&
                            nameAttrValue == "$packageName.$receiverNotExported"
                        val isCustomPermission = updateOtherPermissions == true &&
                            nameAttrValue.startsWith(packageName)

                        isReceiverPermission || isCustomPermission
                    }
                    .forEach { element ->
                        element[ANDROID_NAME_ATTR] = element[ANDROID_NAME_ATTR].replace(
                            oldValue = packageName,
                            newValue = newPackageName,
                        )
                    }
            }

            if (updateProviders == true) {
                val authoritiesAttr = "android:authorities"

                manifest
                    .getElementsByTagName("provider")
                    .asElementSequence()
                    .filter { it[authoritiesAttr].startsWith(packageName) }
                    .forEach { provider ->
                        provider[authoritiesAttr] = provider[authoritiesAttr].replace(
                            oldValue = packageName,
                            newValue = newPackageName,
                        )
                    }
            }
        }
    }
}
