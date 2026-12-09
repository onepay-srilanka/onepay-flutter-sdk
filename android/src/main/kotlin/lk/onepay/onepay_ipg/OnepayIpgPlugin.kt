package lk.onepay.onepay_ipg

import android.app.Activity
import android.content.Intent
import com.google.android.gms.common.api.ApiException
import com.google.android.gms.wallet.AutoResolveHelper
import com.google.android.gms.wallet.IsReadyToPayRequest
import com.google.android.gms.wallet.PaymentData
import com.google.android.gms.wallet.PaymentDataRequest
import com.google.android.gms.wallet.PaymentsClient
import com.google.android.gms.wallet.Wallet
import com.google.android.gms.wallet.WalletConstants
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.embedding.engine.plugins.activity.ActivityAware
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding
import io.flutter.plugin.common.PluginRegistry

/**
 * Bridges Google Pay to Dart through the Pigeon-generated [OnepayIpgHostApi].
 * The card form, wallets and 3-D Secure page are rendered in Dart.
 */
class OnepayIpgPlugin :
    FlutterPlugin,
    ActivityAware,
    OnepayIpgHostApi,
    PluginRegistry.ActivityResultListener {

    private var activity: Activity? = null
    private var binding: ActivityPluginBinding? = null
    private var pending: ((Result<NativeWalletResult>) -> Unit)? = null

    override fun onAttachedToEngine(flutterPluginBinding: FlutterPlugin.FlutterPluginBinding) {
        OnepayIpgHostApi.setUp(flutterPluginBinding.binaryMessenger, this)
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        OnepayIpgHostApi.setUp(binding.binaryMessenger, null)
    }

    override fun onAttachedToActivity(binding: ActivityPluginBinding) {
        this.binding = binding
        activity = binding.activity
        binding.addActivityResultListener(this)
    }

    override fun onDetachedFromActivityForConfigChanges() = detach()
    override fun onReattachedToActivityForConfigChanges(binding: ActivityPluginBinding) =
        onAttachedToActivity(binding)

    override fun onDetachedFromActivity() = detach()

    private fun detach() {
        binding?.removeActivityResultListener(this)
        binding = null
        activity = null
    }

    private fun client(environment: NativeWalletEnvironment): PaymentsClient? {
        val current = activity ?: return null
        val env = if (environment == NativeWalletEnvironment.PRODUCTION) {
            WalletConstants.ENVIRONMENT_PRODUCTION
        } else {
            WalletConstants.ENVIRONMENT_TEST
        }
        val options = Wallet.WalletOptions.Builder().setEnvironment(env).build()
        return Wallet.getPaymentsClient(current, options)
    }

    override fun isNativeWalletReady(
        environment: NativeWalletEnvironment,
        isReadyToPayRequestJson: String,
        callback: (Result<Boolean>) -> Unit,
    ) {
        val paymentsClient = client(environment)
        if (paymentsClient == null) {
            callback(Result.success(false))
            return
        }
        val request = try {
            IsReadyToPayRequest.fromJson(isReadyToPayRequestJson)
        } catch (e: Exception) {
            callback(Result.success(false))
            return
        }
        paymentsClient.isReadyToPay(request).addOnCompleteListener { task ->
            callback(Result.success(task.isSuccessful && task.result == true))
        }
    }

    override fun requestNativeWallet(
        environment: NativeWalletEnvironment,
        paymentDataRequestJson: String,
        callback: (Result<NativeWalletResult>) -> Unit,
    ) {
        val current = activity
        val paymentsClient = client(environment)
        if (current == null || paymentsClient == null) {
            callback(Result.success(NativeWalletResult(NativeWalletStatus.UNAVAILABLE, null, "No foreground activity")))
            return
        }
        if (pending != null) {
            callback(Result.success(NativeWalletResult(NativeWalletStatus.ERROR, null, "A request is already in progress")))
            return
        }
        val request = try {
            PaymentDataRequest.fromJson(paymentDataRequestJson)
        } catch (e: Exception) {
            callback(Result.success(NativeWalletResult(NativeWalletStatus.ERROR, null, "Invalid payment request")))
            return
        }
        pending = callback
        AutoResolveHelper.resolveTask(paymentsClient.loadPaymentData(request), current, LOAD_PAYMENT_DATA_REQUEST_CODE)
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?): Boolean {
        if (requestCode != LOAD_PAYMENT_DATA_REQUEST_CODE) return false
        val callback = pending ?: return true
        pending = null
        val result = when (resultCode) {
            Activity.RESULT_OK -> {
                val paymentData = data?.let { PaymentData.getFromIntent(it) }
                if (paymentData != null) {
                    NativeWalletResult(NativeWalletStatus.SUCCESS, paymentData.toJson(), null)
                } else {
                    NativeWalletResult(NativeWalletStatus.ERROR, null, "Empty payment data")
                }
            }
            Activity.RESULT_CANCELED -> NativeWalletResult(NativeWalletStatus.CANCELLED, null, null)
            AutoResolveHelper.RESULT_ERROR -> {
                val status = data?.let { AutoResolveHelper.getStatusFromIntent(it) }
                NativeWalletResult(NativeWalletStatus.ERROR, null, status?.statusMessage ?: "Google Pay error")
            }
            else -> NativeWalletResult(NativeWalletStatus.ERROR, null, "Unexpected result $resultCode")
        }
        callback(Result.success(result))
        return true
    }

    private companion object {
        const val LOAD_PAYMENT_DATA_REQUEST_CODE = 9137
    }
}
