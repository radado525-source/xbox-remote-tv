package sk.prehrajtv.googletv.core.config

import android.content.Context
import okhttp3.OkHttpClient
import sk.prehrajtv.googletv.R
import java.security.KeyStore
import java.security.cert.CertificateFactory
import java.security.cert.X509Certificate
import java.util.concurrent.TimeUnit
import javax.net.ssl.SSLContext
import javax.net.ssl.TrustManagerFactory
import javax.net.ssl.X509TrustManager

/**
 * Builds an OkHttpClient whose X509TrustManager combines Android's system root CAs
 * with the up-to-date Mozilla Root CA bundle (R.raw.modern_roots, including GlobalSign Root R46
 * and Let's Encrypt ISRG Root X1) so Android 8/9 devices like Xiaomi Mi Box 3 verify modern
 * CDN TLS certificates cleanly.
 */
object ModernTlsHelper {
    fun buildOkHttpClient(context: Context): OkHttpClient {
        val builder = OkHttpClient.Builder()
            .followRedirects(true)
            .followSslRedirects(true)
            .connectTimeout(20, TimeUnit.SECONDS)
            .readTimeout(30, TimeUnit.SECONDS)

        runCatching {
            val keyStore = KeyStore.getInstance(KeyStore.getDefaultType()).apply { load(null, null) }

            // 1. Copy Android system trusted CAs
            val sysTmf = TrustManagerFactory.getInstance(TrustManagerFactory.getDefaultAlgorithm()).apply {
                init(null as KeyStore?)
            }
            val sysTm = sysTmf.trustManagers.filterIsInstance<X509TrustManager>().first()
            var idx = 0
            for (cert in sysTm.acceptedIssuers) {
                keyStore.setCertificateEntry("sys_${idx++}", cert)
            }

            // 2. Add modern Mozilla Root CAs (GlobalSign Root R46, ISRG Root X1, etc.)
            val cf = CertificateFactory.getInstance("X.509")
            context.resources.openRawResource(R.raw.modern_roots).use { input ->
                val certs = cf.generateCertificates(input)
                for (cert in certs) {
                    if (cert is X509Certificate) {
                        keyStore.setCertificateEntry("mod_${idx++}", cert)
                    }
                }
            }

            val combinedTmf = TrustManagerFactory.getInstance(TrustManagerFactory.getDefaultAlgorithm()).apply {
                init(keyStore)
            }
            val combinedTm = combinedTmf.trustManagers.filterIsInstance<X509TrustManager>().first()
            val sslContext = SSLContext.getInstance("TLS").apply {
                init(null, arrayOf(combinedTm), null)
            }
            builder.sslSocketFactory(sslContext.socketFactory, combinedTm)
        }

        return builder.build()
    }
}
