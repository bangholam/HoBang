package com.hobang.cardash.ui

import android.graphics.Color
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.os.Bundle
import android.text.Editable
import android.text.TextUtils
import android.text.TextWatcher
import android.util.TypedValue
import android.view.Gravity
import android.view.ViewGroup
import android.widget.EditText
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.Switch
import android.widget.TextView
import androidx.appcompat.app.AppCompatActivity
import androidx.recyclerview.widget.LinearLayoutManager
import androidx.recyclerview.widget.RecyclerView
import com.hobang.cardash.core.AppLauncher
import com.hobang.cardash.core.AppPrefs
import com.hobang.cardash.core.InstalledApp
import com.hobang.cardash.core.ThemePalette

class AppSelectorActivity : AppCompatActivity() {

    private lateinit var prefs: AppPrefs
    private lateinit var palette: ThemePalette
    private lateinit var adapter: AppListAdapter
    private var allApps: List<InstalledApp> = emptyList()
    private val enabledSet = HashSet<String>()

    private val density by lazy { resources.displayMetrics.density }
    private fun dp(v: Int): Int = (v * density).toInt()

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        prefs = AppPrefs(this)
        palette = prefs.currentPalette()
        enabledSet.addAll(prefs.getEnabledPackages())

        val root = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setBackgroundColor(palette.bg)
            setPadding(dp(12), dp(12), dp(12), dp(12))
        }

        // Top bar
        val topBar = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            layoutParams = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT,
                LinearLayout.LayoutParams.WRAP_CONTENT
            ).apply { bottomMargin = dp(10) }
        }

        val backBtn = TextView(this).apply {
            text = "← Xong"
            setTextColor(Color.WHITE)
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 14f)
            typeface = Typeface.DEFAULT_BOLD
            background = GradientDrawable().apply {
                setColor(Color.parseColor("#2474F5"))
                cornerRadius = dp(8).toFloat()
            }
            setPadding(dp(14), dp(8), dp(14), dp(8))
            setOnClickListener { finish() }
        }

        val titleView = TextView(this).apply {
            text = "Chọn ứng dụng cho HoBang"
            setTextColor(palette.textPrimary)
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 18f)
            typeface = Typeface.DEFAULT_BOLD
            layoutParams = LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f).apply {
                marginStart = dp(12)
            }
        }

        topBar.addView(backBtn)
        topBar.addView(titleView)

        // Search input
        val searchBox = EditText(this).apply {
            hint = "Tìm ứng dụng (Google Maps, YouTube, Zing MP3...)"
            setHintTextColor(palette.textSecondary)
            setTextColor(palette.textPrimary)
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 14f)
            setSingleLine(true)
            background = GradientDrawable().apply {
                setColor(palette.surface)
                cornerRadius = dp(10).toFloat()
                setStroke(dp(1), palette.border)
            }
            setPadding(dp(12), dp(10), dp(12), dp(10))
            layoutParams = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT,
                LinearLayout.LayoutParams.WRAP_CONTENT
            ).apply { bottomMargin = dp(10) }
        }

        val recycler = RecyclerView(this).apply {
            layoutManager = LinearLayoutManager(this@AppSelectorActivity)
            layoutParams = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT,
                0,
                1f
            )
        }

        allApps = AppLauncher.loadInstalledApps(this, onlyAllowed = false, prefs = prefs)
        adapter = AppListAdapter(allApps)
        recycler.adapter = adapter

        searchBox.addTextChangedListener(object : TextWatcher {
            override fun beforeTextChanged(s: CharSequence?, start: Int, count: Int, after: Int) {}
            override fun onTextChanged(s: CharSequence?, start: Int, before: Int, count: Int) {
                val q = s?.toString()?.trim()?.lowercase().orEmpty()
                val filtered = if (q.isEmpty()) {
                    allApps
                } else {
                    allApps.filter {
                        it.label.lowercase().contains(q) || it.packageName.lowercase().contains(q)
                    }
                }
                adapter.update(filtered)
            }
            override fun afterTextChanged(s: Editable?) {}
        })

        root.addView(topBar)
        root.addView(searchBox)
        root.addView(recycler)
        setContentView(root)
    }

    private inner class AppViewHolder(val row: LinearLayout) : RecyclerView.ViewHolder(row) {
        val icon: ImageView = row.findViewById(2001)
        val label: TextView = row.findViewById(2002)
        val pkg: TextView = row.findViewById(2003)
        val toggle: Switch = row.findViewById(2004)
    }

    private inner class AppListAdapter(
        private var items: List<InstalledApp>
    ) : RecyclerView.Adapter<AppViewHolder>() {

        fun update(newItems: List<InstalledApp>) {
            items = newItems
            notifyDataSetChanged()
        }

        override fun getItemCount(): Int = items.size

        override fun onCreateViewHolder(parent: ViewGroup, viewType: Int): AppViewHolder {
            val row = LinearLayout(parent.context).apply {
                orientation = LinearLayout.HORIZONTAL
                gravity = Gravity.CENTER_VERTICAL
                background = GradientDrawable().apply {
                    setColor(palette.surface)
                    cornerRadius = dp(10).toFloat()
                    setStroke(dp(1), palette.border)
                }
                setPadding(dp(10), dp(8), dp(12), dp(8))
                layoutParams = RecyclerView.LayoutParams(
                    RecyclerView.LayoutParams.MATCH_PARENT,
                    RecyclerView.LayoutParams.WRAP_CONTENT
                ).apply { bottomMargin = dp(6) }
            }

            val icon = ImageView(parent.context).apply {
                id = 2001
                layoutParams = LinearLayout.LayoutParams(dp(40), dp(40)).apply {
                    marginEnd = dp(12)
                }
            }

            val textCol = LinearLayout(parent.context).apply {
                orientation = LinearLayout.VERTICAL
                layoutParams = LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f)
            }

            val label = TextView(parent.context).apply {
                id = 2002
                setTextColor(palette.textPrimary)
                setTextSize(TypedValue.COMPLEX_UNIT_SP, 15f)
                typeface = Typeface.DEFAULT_BOLD
                maxLines = 1
                ellipsize = TextUtils.TruncateAt.END
            }

            val pkg = TextView(parent.context).apply {
                id = 2003
                setTextColor(palette.textSecondary)
                setTextSize(TypedValue.COMPLEX_UNIT_SP, 11f)
                maxLines = 1
                ellipsize = TextUtils.TruncateAt.END
            }

            textCol.addView(label)
            textCol.addView(pkg)

            val toggle = Switch(parent.context).apply {
                id = 2004
            }

            row.addView(icon)
            row.addView(textCol)
            row.addView(toggle)
            return AppViewHolder(row)
        }

        override fun onBindViewHolder(holder: AppViewHolder, position: Int) {
            val app = items[position]
            holder.label.text = app.label
            holder.pkg.text = app.packageName
            holder.icon.setImageDrawable(AppLauncher.getAppIcon(this@AppSelectorActivity, app.packageName))

            holder.toggle.setOnCheckedChangeListener(null)
            holder.toggle.isChecked = enabledSet.contains(app.packageName)
            holder.toggle.setOnCheckedChangeListener { _, isChecked ->
                if (isChecked) enabledSet.add(app.packageName) else enabledSet.remove(app.packageName)
                prefs.setPackageEnabled(app.packageName, isChecked)
                if (isChecked && prefs.allowAllApps) {
                    // Tắt chế độ "cho phép tất cả" nếu người dùng đang tự chọn lọc thủ công
                    prefs.allowAllApps = false
                }
            }
            holder.row.setOnClickListener {
                holder.toggle.isChecked = !holder.toggle.isChecked
            }
        }
    }
}
