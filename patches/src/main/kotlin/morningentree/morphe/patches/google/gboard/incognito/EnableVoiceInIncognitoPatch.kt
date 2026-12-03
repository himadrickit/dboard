package morningentree.morphe.patches.google.gboard.incognito

import app.morphe.patcher.extensions.InstructionExtensions.addInstruction
import app.morphe.patcher.extensions.InstructionExtensions.getInstruction
import app.morphe.patcher.extensions.InstructionExtensions.removeInstructions
import app.morphe.patcher.extensions.InstructionExtensions.replaceInstruction
import app.morphe.patcher.patch.bytecodePatch
import com.android.tools.smali.dexlib2.iface.instruction.OneRegisterInstruction
import morningentree.morphe.patches.google.gboard.shared.COMPATIBILITY_GBOARD
import java.util.logging.Logger

/**
 * Stock Gboard disables voice typing, dictation, and clipboard-paste in ANY input field that asks
 * for incognito mode on its own (EditorInfo.imeOptions & IME_FLAG_NO_PERSONALIZED_LEARNING) — a
 * browser's incognito tab, a password field, etc. This happens whether or not Dboard's own
 * "Always incognito mode" patch is enabled: that patch only controls whether Dboard *forces*
 * every field into incognito, it doesn't control whether incognito fields keep these three
 * features. Previously the un-gating logic for all three lived only inside
 * [alwaysIncognitoPatch]'s execute block, so it never ran unless that patch was turned on (it
 * defaults off). This patch pulls that logic out on its own, defaulted on, so voice/dictation/
 * clipboard keep working in incognito-requesting fields without having to force incognito mode
 * everywhere.
 */
@Suppress("unused")
val enableVoiceInIncognitoPatch = bytecodePatch(
    name = "Enable voice typing & clipboard in incognito",
    description = "Keeps voice typing, dictation, and clipboard paste working in any input field " +
        "that requests incognito mode on its own (a browser's incognito tab, a password field, " +
        "etc.), regardless of whether \"Always incognito mode\" is on. Stock Gboard blocks all " +
        "three there by default; this un-gates just those three without forcing incognito " +
        "(no personalization/learning disabled) anywhere else.",
    default = true,
) {
    compatibleWith(COMPATIBILITY_GBOARD)

    val logger = Logger.getLogger(this::class.java.name)

    execute {
        runCatching {
            OnPrimaryClipChangedFingerprint.method.apply {
                val matches = OnPrimaryClipChangedFingerprint.instructionMatches
                val startIndex = matches.first().index
                val endIndex = matches.last().index
                removeInstructions(
                    index = startIndex,
                    count = (endIndex - startIndex) + 1,
                )
            }
        }.onSuccess {
            logger.info("[Found] Enabled clipboard in incognito.")
        }.onFailure {
            logger.warning("[Skipped] Could not enable clipboard in incognito: ${it.message}")
        }

        val dictationGatePatched = runCatching {
            DictationIncognitoGateFingerprint.method.apply {
                val ifNezIndex = DictationIncognitoGateFingerprint.instructionMatches[1].index
                replaceInstruction(ifNezIndex, "nop")
            }
        }.onSuccess {
            logger.info("[Found] Enabled dictation in incognito (18.x gate).")
        }.onFailure {
            logger.info("[Skipped] Dictation-in-incognito gate not found (older Gboard?): ${it.message}")
        }.isSuccess

        runCatching {
            EnableVoiceTypingFingerprint.method.apply {
                val index = EnableVoiceTypingFingerprint.instructionMatches.last().index
                val register = getInstruction<OneRegisterInstruction>(index).registerA
                addInstruction(index, "const/4 v$register, 0x0")
            }
        }.onSuccess {
            logger.info("[Found] Enabled voice typing in incognito (legacy gate).")
        }.onFailure {
            if (!dictationGatePatched) {
                logger.warning("[Skipped] Could not enable voice typing in incognito: ${it.message}")
            }
        }
    }
}
