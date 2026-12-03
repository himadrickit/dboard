package morningentree.morphe.patches.google.gboard.incognito

import app.morphe.patcher.extensions.InstructionExtensions.getInstruction
import app.morphe.patcher.extensions.InstructionExtensions.replaceInstruction
import app.morphe.patcher.patch.PatchException
import app.morphe.patcher.patch.bytecodePatch
import com.android.tools.smali.dexlib2.iface.instruction.FiveRegisterInstruction
import morningentree.morphe.patches.google.gboard.detection.signature.bypassSignaturePatch
import morningentree.morphe.patches.google.gboard.shared.COMPATIBILITY_GBOARD
import morningentree.morphe.util.returnEarly

@Suppress("unused")
val alwaysIncognitoPatch = bytecodePatch(
    name = "Always incognito mode",
    description = "Always opens Gboard in incognito mode to disable typing-history collection and " +
        "personalization. Clipboard and voice typing are kept working in incognito by the " +
        "separate \"Enable voice typing & clipboard in incognito\" patch (on by default), which " +
        "this patch depends on, so enabling this one never breaks them. Off by default in " +
        "Dboard: this is a bigger UX trade than a privacy one — it also means Gboard never " +
        "learns new words, which is a real cost for daily typing. Dboard's other privacy " +
        "patches (network blocking, telemetry/federated-learning disable) don't depend on this " +
        "one being on. Turn it on yourself if you want it anyway.",
    default = false,
) {
    compatibleWith(COMPATIBILITY_GBOARD)

    dependsOn(bypassSignaturePatch, enableVoiceInIncognitoPatch)

    execute {
        val incognitoMethod = IsIncognitoModeFingerprint.methodOrNull
            ?: IsIncognitoModeV2Fingerprint.methodOrNull
            ?: IsIncognitoModeInlinedFingerprint.methodOrNull
            ?: throw PatchException("Failed to force-enable incognito mode.")

        when (incognitoMethod) {
            IsIncognitoModeInlinedFingerprint.methodOrNull -> {
                val matches = IsIncognitoModeInlinedFingerprint.instructionMatches
                val requestIncognitoModeIndex = matches.last().index
                val isIncognitoModeIndex = requestIncognitoModeIndex - 1

                val register = incognitoMethod
                    .getInstruction<FiveRegisterInstruction>(requestIncognitoModeIndex)
                    .registerD

                incognitoMethod.replaceInstruction(
                    index = isIncognitoModeIndex,
                    smaliInstruction = "const/4 v$register, 0x1",
                )
            }
            else -> incognitoMethod.returnEarly(true)
        }
    }
}
