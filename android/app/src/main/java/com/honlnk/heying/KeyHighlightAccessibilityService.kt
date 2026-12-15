package com.honlnk.heying

import android.accessibilityservice.AccessibilityService
import android.accessibilityservice.AccessibilityServiceInfo
import android.content.ComponentName
import android.content.Context
import android.view.accessibility.AccessibilityEvent
import android.view.accessibility.AccessibilityManager

/**
 * 按键高亮无障碍服务：只监听文本变化事件，从新旧文本中提取新插入的字母并送给悬浮面板。
 * 不读取窗口节点树（canRetrieveWindowContent=false），不保存任何输入内容，忽略密码框与自身应用。
 */
class KeyHighlightAccessibilityService : AccessibilityService() {

    override fun onServiceConnected() {
        super.onServiceConnected()
        val info = (serviceInfo ?: AccessibilityServiceInfo()).apply {
            eventTypes = AccessibilityEvent.TYPE_VIEW_TEXT_CHANGED
            feedbackType = AccessibilityServiceInfo.FEEDBACK_GENERIC
            notificationTimeout = 50
            flags = AccessibilityServiceInfo.FLAG_INCLUDE_NOT_IMPORTANT_VIEWS
            packageNames = null
        }
        setServiceInfo(info)
    }

    override fun onAccessibilityEvent(event: AccessibilityEvent?) {
        if (event == null || event.eventType != AccessibilityEvent.TYPE_VIEW_TEXT_CHANGED) return
        if (event.isPassword) return
        val packageName = event.packageName?.toString()
        if (packageName == null || packageName == this.packageName) return

        val before = event.beforeText?.toString()
        val after = event.text?.firstOrNull()?.toString()
        val letters = KeyHighlightExtractor.extractAddedLetters(before, after)
        if (letters.isNotEmpty()) KeyHighlightBus.dispatch(letters)
    }

    override fun onInterrupt() {
        // 服务被系统中断时无需处理；重新开启后会再次收到 onServiceConnected。
    }

    companion object {
        fun isEnabled(context: Context): Boolean {
            val manager = context.getSystemService(Context.ACCESSIBILITY_SERVICE) as? AccessibilityManager
                ?: return false
            return manager.getEnabledAccessibilityServiceList(AccessibilityServiceInfo.FEEDBACK_ALL_MASK)
                .any { info ->
                    val serviceInfo = info.resolveInfo?.serviceInfo ?: return@any false
                    serviceInfo.packageName == context.packageName &&
                        serviceInfo.name == KeyHighlightAccessibilityService::class.java.name
                }
        }

        fun componentName(context: Context): ComponentName =
            ComponentName(context, KeyHighlightAccessibilityService::class.java)
    }
}
