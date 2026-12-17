package com.memorybox.memorybox

import android.Manifest
import android.content.Context
import android.content.pm.PackageManager
import android.location.Address
import android.location.Geocoder
import android.location.Location
import android.location.LocationListener
import android.location.LocationManager
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.util.Log
import androidx.core.content.ContextCompat
import java.util.Locale
import java.util.concurrent.Executors

object LocationContextHelper {
    private const val TAG = "LocationContext"
    private const val PREFS_NAME = "memorybox_location_prefs"
    private const val KEY_ENABLED = "enabled"
    private val executor = Executors.newSingleThreadExecutor()
    private val mainHandler = Handler(Looper.getMainLooper())

    fun isEnabled(context: Context): Boolean {
        return context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            .getBoolean(KEY_ENABLED, false)
    }

    fun setEnabled(context: Context, enabled: Boolean) {
        context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            .edit()
            .putBoolean(KEY_ENABLED, enabled)
            .apply()
    }

    fun hasPermission(context: Context): Boolean {
        val coarse = ContextCompat.checkSelfPermission(
            context,
            Manifest.permission.ACCESS_COARSE_LOCATION,
        ) == PackageManager.PERMISSION_GRANTED
        val fine = ContextCompat.checkSelfPermission(
            context,
            Manifest.permission.ACCESS_FINE_LOCATION,
        ) == PackageManager.PERMISSION_GRANTED
        return coarse || fine
    }

    fun getCurrentLocation(
        context: Context,
        callback: (Map<String, Any?>?) -> Unit,
    ) {
        if (!hasPermission(context)) {
            callback(null)
            return
        }

        val lm = context.getSystemService(Context.LOCATION_SERVICE) as LocationManager
        val bestLast = findBestLastKnownLocation(lm)
        val thirtyMinAgo = System.currentTimeMillis() - (30L * 60L * 1000L)
        if (bestLast != null && bestLast.time >= thirtyMinAgo) {
            resolvePlaceAndDeliver(context, bestLast, callback)
            return
        }

        val provider = when {
            lm.isProviderEnabled(LocationManager.NETWORK_PROVIDER) -> LocationManager.NETWORK_PROVIDER
            lm.isProviderEnabled(LocationManager.GPS_PROVIDER) -> LocationManager.GPS_PROVIDER
            else -> null
        }

        if (provider == null) {
            if (bestLast != null) {
                resolvePlaceAndDeliver(context, bestLast, callback)
            } else {
                callback(null)
            }
            return
        }

        var delivered = false
        val deliverOnce: (Location?) -> Unit = { loc ->
            if (!delivered) {
                delivered = true
                val chosen = loc ?: bestLast
                if (chosen != null) {
                    resolvePlaceAndDeliver(context, chosen, callback)
                } else {
                    mainHandler.post { callback(null) }
                }
            }
        }

        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                lm.getCurrentLocation(
                    provider,
                    null,
                    executor,
                ) { location ->
                    deliverOnce(location)
                }
            } else {
                val listener = object : LocationListener {
                    override fun onLocationChanged(location: Location) {
                        try {
                            lm.removeUpdates(this)
                        } catch (_: Exception) {}
                        deliverOnce(location)
                    }

                    @Deprecated("Deprecated in Java")
                    override fun onStatusChanged(provider: String?, status: Int, extras: Bundle?) {}
                    override fun onProviderEnabled(provider: String) {}
                    override fun onProviderDisabled(provider: String) {}
                }
                @Suppress("DEPRECATION")
                lm.requestSingleUpdate(provider, listener, Looper.getMainLooper())
            }
            mainHandler.postDelayed({ deliverOnce(null) }, 6000L)
        } catch (e: SecurityException) {
            Log.e(TAG, "Location permission missing", e)
            deliverOnce(null)
        } catch (e: Exception) {
            Log.e(TAG, "Failed to get current location", e)
            deliverOnce(null)
        }
    }

    private fun findBestLastKnownLocation(lm: LocationManager): Location? {
        val providers = listOf(
            LocationManager.GPS_PROVIDER,
            LocationManager.NETWORK_PROVIDER,
            LocationManager.PASSIVE_PROVIDER,
        )
        var best: Location? = null
        for (provider in providers) {
            try {
                val loc = lm.getLastKnownLocation(provider) ?: continue
                if (best == null || loc.time > best.time) {
                    best = loc
                }
            } catch (_: SecurityException) {
            } catch (_: Exception) {}
        }
        return best
    }

    private fun resolvePlaceAndDeliver(
        context: Context,
        location: Location,
        callback: (Map<String, Any?>?) -> Unit,
    ) {
        val deliver: (String?) -> Unit = { placeName ->
            val payload = mapOf<String, Any?>(
                "latitude" to location.latitude,
                "longitude" to location.longitude,
                "locationName" to placeName,
            )
            mainHandler.post { callback(payload) }
        }

        if (!Geocoder.isPresent()) {
            deliver(null)
            return
        }

        try {
            val geocoder = Geocoder(context, Locale.getDefault())
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                geocoder.getFromLocation(
                    location.latitude,
                    location.longitude,
                    1,
                    object : Geocoder.GeocodeListener {
                        override fun onGeocode(addresses: MutableList<Address>) {
                            deliver(formatAddress(addresses.firstOrNull()))
                        }

                        override fun onError(errorMessage: String?) {
                            deliver(null)
                        }
                    },
                )
            } else {
                executor.execute {
                    val place = try {
                        @Suppress("DEPRECATION")
                        val addresses = geocoder.getFromLocation(
                            location.latitude,
                            location.longitude,
                            1,
                        )
                        formatAddress(addresses?.firstOrNull())
                    } catch (_: Exception) {
                        null
                    }
                    deliver(place)
                }
            }
        } catch (_: Exception) {
            deliver(null)
        }
    }

    private fun formatAddress(address: Address?): String? {
        if (address == null) return null
        val parts = listOfNotNull(
            address.subLocality?.takeIf { it.isNotBlank() }
                ?: address.locality?.takeIf { it.isNotBlank() },
            address.locality?.takeIf {
                it.isNotBlank() && it != address.subLocality
            } ?: address.adminArea?.takeIf { it.isNotBlank() },
        ).distinct()
        return parts.joinToString(", ").takeIf { it.isNotBlank() }
    }
}
