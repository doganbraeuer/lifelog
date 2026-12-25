package at.ac.plus.lifelog

import android.content.Context
import android.content.Intent
import com.dexterous.flutterlocalnotifications.ScheduledNotificationBootReceiver
import org.json.JSONArray
import org.json.JSONObject
import java.time.Duration
import java.time.Instant
import java.time.LocalDateTime
import java.time.ZoneId

/**
 * After a restart of the phone and after an update of the app, Android has
 * forgotten the planned reminders. The package flutter_local_notifications
 * plans its stored list again, and everything in it that is past comes at
 * once, however old it is. The text of a reminder names only a time, so the
 * 08:00 of days ago would look like today's.
 *
 * This receiver stands in the manifest in place of the package's. It first
 * takes the reminders that are too old out of that list, then lets the
 * package do its work. Dart comes too late for it: the app has not run yet.
 *
 * It relies on where and how the package stores its list. Written for
 * version 23.0.4; test/platform/boot_receiver_test.dart fails when the
 * version changes.
 */
class ReminderBootReceiver : ScheduledNotificationBootReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        try {
            dropOldReminders(context)
        } catch (_: Exception) {
            // The list stays as it was. An old reminder is better than one
            // that is lost.
        }
        super.onReceive(context, intent)
    }

    private fun dropOldReminders(context: Context) {
        val stored = context.getSharedPreferences(STORED_LIST, Context.MODE_PRIVATE)
        val list = stored.getString(STORED_LIST, null) ?: return
        val kept = withoutOldReminders(list, Instant.now())
        if (kept != list) stored.edit().putString(STORED_LIST, kept).apply()
    }
}

/** The package's name for its preferences and for the list in them. */
private const val STORED_LIST = "scheduled_notifications"

/**
 * How late a ring of an alarm, or any other reminder, may still come. The
 * same limits as `ringLateAtMost` and `reminderLateAtMost` in
 * lib/reminders/reminder_plan.dart.
 */
private val RING_LATE_AT_MOST = Duration.ofHours(1)
private val REMINDER_LATE_AT_MOST = Duration.ofHours(12)

/** The channel of the rings, `alarmTone` in lib/platform/reminders.dart. */
private const val RING_CHANNEL = "routine_alarm"

/** What the package stores with a reminder that comes again and again. */
private val REPEATS = listOf(
    "repeatInterval",
    "repeatIntervalMilliseconds",
    "scheduledNotificationRepeatFrequency",
    "matchDateTimeComponents",
)

/**
 * [list], the JSON the package stores, without the reminders that are too
 * old at [now]. An entry goes only if it is understood completely: it comes
 * once, and its time can be read. [list] itself if none goes.
 */
internal fun withoutOldReminders(list: String, now: Instant): String {
    val entries = JSONArray(list)
    val kept = JSONArray()
    for (i in 0 until entries.length()) {
        val entry = entries.get(i)
        if (entry !is JSONObject || !isTooOld(entry, now)) kept.put(entry)
    }
    return if (kept.length() == entries.length()) list else kept.toString()
}

private fun isTooOld(entry: JSONObject, now: Instant): Boolean {
    if (REPEATS.any { !entry.isNull(it) }) return false
    val due = try {
        LocalDateTime.parse(entry.getString("scheduledDateTime"))
            .atZone(ZoneId.of(entry.getString("timeZoneName")))
            .toInstant()
    } catch (_: Exception) {
        return false
    }
    val lateAtMost =
        if (entry.optString("channelId") == RING_CHANNEL) RING_LATE_AT_MOST else REMINDER_LATE_AT_MOST
    return Duration.between(due, now) > lateAtMost
}
