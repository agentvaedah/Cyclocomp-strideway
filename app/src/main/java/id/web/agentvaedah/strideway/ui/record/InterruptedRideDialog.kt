package id.web.agentvaedah.strideway.ui.record

import android.Manifest
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.material3.*
import androidx.compose.runtime.*

@Composable
internal fun InterruptedRideDialog(name: String, error: String?, resume: () -> Unit, finish: () -> Unit) {
    var denied by remember { mutableStateOf(false) }
    val launcher = rememberLauncherForActivityResult(ActivityResultContracts.RequestMultiplePermissions()) {
        denied = it[Manifest.permission.ACCESS_FINE_LOCATION] != true
        if (!denied) resume()
    }
    AlertDialog(onDismissRequest = {}, title = { Text("Lanjutkan rekaman terakhir?") },
        text = { Text(buildString {
            append("Sesi “$name” terputus. Lanjutkan aktivitas yang sama dalam tampilan metrik tanpa peta, atau simpan sampai checkpoint terakhir. Waktu saat aplikasi tertutup tidak dihitung sebagai waktu bergerak.")
            if (denied) append("\n\nIzinkan lokasi presisi untuk melanjutkan.")
            else if (error != null) append("\n\n$error")
        }) },
        confirmButton = { TextButton(onClick = { launcher.launch(arrayOf(
            Manifest.permission.ACCESS_COARSE_LOCATION, Manifest.permission.ACCESS_FINE_LOCATION)) }) { Text("Lanjutkan sesi") } },
        dismissButton = { TextButton(onClick = finish) { Text("Akhiri dan simpan") } })
}
