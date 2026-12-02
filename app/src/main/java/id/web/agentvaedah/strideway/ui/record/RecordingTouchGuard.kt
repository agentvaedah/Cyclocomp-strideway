package id.web.agentvaedah.strideway.ui.record

import android.os.SystemClock
import android.view.WindowManager
import android.view.KeyEvent
import androidx.compose.foundation.focusable
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.input.key.onPreviewKeyEvent
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.tween
import androidx.compose.foundation.background
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.layout.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.input.pointer.PointerEventPass
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.semantics.onLongClick
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import androidx.compose.ui.window.DialogWindowProvider
import id.web.agentvaedah.strideway.ui.theme.Palette
import kotlinx.coroutines.delay

private const val IDLE_MS = 30_000L
private const val HOLD_MS = 2_000L
internal val LocalLockRide = staticCompositionLocalOf<() -> Unit> { {} }
internal val LocalRideTouchObserver = staticCompositionLocalOf<Modifier> { Modifier }

@Composable
internal fun RecordingTouchGuard(enabled: Boolean, onHardwareKey: (KeyEvent) -> Boolean, content: @Composable () -> Unit) {
    var locked by rememberSaveable(enabled) { mutableStateOf(false) }
    var lastTouch by remember(enabled) { mutableLongStateOf(SystemClock.elapsedRealtime()) }
    LaunchedEffect(enabled, locked) {
        if (enabled && !locked) {
            do {
                val remaining = IDLE_MS - (SystemClock.elapsedRealtime() - lastTouch)
                if (remaining <= 0) break
                delay(remaining)
            } while (true)
            locked = true
        }
    }
    val observer = if (enabled && !locked) Modifier.pointerInput(Unit) {
        awaitPointerEventScope {
            while (true) {
                awaitPointerEvent(PointerEventPass.Initial)
                lastTouch = SystemClock.elapsedRealtime()
            }
        }
    } else Modifier
    Box(Modifier.fillMaxSize().then(observer)) {
        CompositionLocalProvider(LocalLockRide provides { locked = true }, LocalRideTouchObserver provides observer) { content() }
    }
    if (enabled && locked) {
        // A separate window also shields native map gestures, bottom navigation and any open dialog.
        Dialog(onDismissRequest = {}, properties = DialogProperties(
            dismissOnBackPress = false, dismissOnClickOutside = false, usePlatformDefaultWidth = false,
            decorFitsSystemWindows = false,
        )) {
            val window = (LocalView.current.parent as? DialogWindowProvider)?.window
            SideEffect { window?.setDimAmount(.08f); window?.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON) }
            val unlock = { lastTouch = SystemClock.elapsedRealtime(); locked = false }
            val focus = remember { FocusRequester() }
            LaunchedEffect(focus) { focus.requestFocus() }
            Box(Modifier.fillMaxSize().onPreviewKeyEvent { onHardwareKey(it.nativeKeyEvent) }
                .focusRequester(focus).focusable().safeDrawingPadding().padding(16.dp), contentAlignment = Alignment.BottomCenter) {
                UnlockHandle(unlock)
            }
        }
    }
}

@Composable
private fun UnlockHandle(onUnlock: () -> Unit) {
    var holding by remember { mutableStateOf(false) }
    val progress by animateFloatAsState(if (holding) 1f else 0f, tween(if (holding) HOLD_MS.toInt() else 0), label = "unlock")
    val unlock by rememberUpdatedState(onUnlock)
    Column(Modifier.fillMaxWidth().background(Palette.Surface, MaterialTheme.shapes.large)
        .semantics(mergeDescendants = true) { onLongClick("Buka kunci sentuh") { unlock(); true } }
        .pointerInput(Unit) {
            awaitEachGesture {
                val down = awaitFirstDown()
                down.consume()
                holding = true
                try {
                    while (true) {
                        val event = awaitPointerEvent()
                        val change = event.changes.singleOrNull() ?: break
                        if (change.id != down.id || change.isConsumed ||
                            (change.position - down.position).getDistance() > 24.dp.toPx() ||
                            change.position.x !in 0f..size.width.toFloat() || change.position.y !in 0f..size.height.toFloat()) break
                        change.consume()
                        if (!change.pressed) {
                            if (change.uptimeMillis - down.uptimeMillis >= HOLD_MS) unlock()
                            break
                        }
                    }
                } finally { holding = false }
            }
        }.padding(14.dp), horizontalAlignment = Alignment.CenterHorizontally) {
        Text("Sentuhan terkunci", color = Palette.Text, style = MaterialTheme.typography.titleMedium)
        Text(if (progress >= 1f) "Lepas untuk membuka" else "Tahan di sini 2 detik untuk membuka",
            color = Palette.TextMuted, style = MaterialTheme.typography.bodyMedium)
        LinearProgressIndicator(progress = { progress }, modifier = Modifier.fillMaxWidth().padding(top = 8.dp))
    }
}
