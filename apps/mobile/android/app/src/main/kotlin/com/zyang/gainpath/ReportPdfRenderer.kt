package com.zyang.gainpath

import android.graphics.Color
import android.graphics.Paint
import android.graphics.Typeface
import android.graphics.pdf.PdfDocument
import kotlin.math.floor
import kotlin.math.min

/** Local, selectable-text A4 reports. No network, screenshots or inferred metrics. */
object ReportPdfRenderer {
    private const val left = 36f
    private const val width = 523f
    private const val bottom = 790f
    private val ink = Color.rgb(25, 15, 46)
    private val muted = Color.rgb(88, 83, 104)
    private val purple = Color.rgb(109, 40, 217)
    private val line = Color.rgb(225, 222, 233)

    private fun text(value: Any?): String {
        require(value is String && value.length <= 10000)
        return value.replace('\u2011', '-').replace('\u2013', '-').replace('\u2014', '-')
    }
    private fun list(value: Any?, max: Int): List<*> {
        require(value is List<*> && value.size <= max)
        return value
    }

    fun render(data: Map<*, *>, active: () -> Boolean, write: (PdfDocument) -> Unit) {
        require(data["schemaVersion"] == 1)
        val title = text(data["title"])
        val subject = text(data["subject"])
        val generated = text(data["generatedAt"])
        val zone = text(data["timeZone"])
        val facts = list(data["scope"], 20).map { it as Map<*, *> }
        val metrics = list(data["metrics"], 20).map { it as Map<*, *> }
        val sections = list(data["sections"], 10000).map { it as Map<*, *> }
        val pdf = PdfDocument()
        val paint = Paint(Paint.ANTI_ALIAS_FLAG)
        var number = 0
        var page: PdfDocument.Page? = null
        var y = 0f
        fun style(size: Float = 10f, bold: Boolean = false, color: Int = ink) {
            paint.textSize = size; paint.color = color
            paint.typeface = Typeface.create("sans-serif", if (bold) Typeface.BOLD else Typeface.NORMAL)
        }
        fun wrap(value: String, cellWidth: Float): List<String> =
            WorkoutReportTextLayout.wrap(value) { s -> paint.breakText(s, true, cellWidth, null) }
        fun draw(value: String, x: Float, baseline: Float) { page!!.canvas.drawText(value, x, baseline, paint) }
        fun startPage() {
            check(active()); number++
            page = pdf.startPage(PdfDocument.PageInfo.Builder(595, 842, number).create())
            style(14f, true, purple); draw("GainPath", left, 34f)
            style(8f, false, muted); draw(if (title == "Coach earnings statement") "COACH EARNINGS" else "TRAINING & PROGRESS", 420f, 33f)
            paint.color = line; page!!.canvas.drawRect(left, 45f, left + width, 46f, paint)
            y = 64f
        }
        fun finishPage() {
            style(8f, false, muted)
            draw("GainPath report | $zone", left, 817f)
            draw("Page $number", 518f, 817f)
            pdf.finishPage(page!!)
        }
        fun space(height: Float) {
            check(active())
            if (y + height > bottom) { finishPage(); startPage() }
        }
        fun paragraph(value: String, size: Float = 10f, bold: Boolean = false, color: Int = ink) {
            style(size, bold, color)
            val lines = wrap(value, width)
            for (s in lines) {
                space(size * 1.4f); style(size, bold, color)
                draw(s, left, y + size); y += size * 1.4f
            }
            y += 5f
        }
        fun sectionTitle(value: String) {
            space(58f); y += 8f
            paragraph(value, 13f, true, purple)
        }
        try {
            startPage()
            paragraph(title, 23f, true)
            paragraph(subject, 11f, false, muted)
            paragraph("Generated $generated | $zone", 8.5f, false, muted)
            y += 5f
            for (fact in facts) paragraph("${text(fact["label"])}: ${text(fact["value"])}", 9.5f)
            y += 8f
            for (pair in metrics.chunked(2)) {
                style(9f)
                val metricWidth = (width - 12f) / 2f
                val prepared = pair.map { fact ->
                    style(9f); val label = wrap(text(fact["label"]), metricWidth - 22f)
                    style(17f, true); val value = wrap(text(fact["value"]), metricWidth - 22f)
                    Pair(label, value)
                }
                val height = prepared.maxOf { it.first.size * 12f + it.second.size * 22f + 24f }
                space(height + 10f)
                for ((i, row) in prepared.withIndex()) {
                    val x = left + i * (metricWidth + 12f)
                    paint.color = Color.rgb(246, 243, 251)
                    page!!.canvas.drawRoundRect(x, y, x + metricWidth, y + height, 6f, 6f, paint)
                    var baseline = y + 17f
                    style(9f, false, muted)
                    for (s in row.first) { draw(s, x + 11f, baseline); baseline += 12f }
                    baseline += 5f; style(17f, true)
                    for (s in row.second) { draw(s, x + 11f, baseline); baseline += 22f }
                }
                y += height + 10f
            }
            for (section in sections) {
                val name = text(section["title"])
                val paragraphs = list(section["paragraphs"], 100000).map { text(it) }
                val columns = list(section["columns"], 8).map { text(it) }
                val rows = list(section["rows"], 100000).map { raw ->
                    list(raw, 8).map { text(it) }.also { require(it.size == columns.size) }
                }
                if (rows.isEmpty() && paragraphs.isEmpty()) continue
                // Keep the heading, introduction, table header and first result together.
                // A long row may still continue, but never leave an empty table heading.
                if (rows.isNotEmpty() && columns.isNotEmpty()) {
                    val raw = (section["weights"] as? List<*>) ?: emptyList<Any>()
                    val ws = if (raw.isEmpty()) columns.map { 1.0 } else raw.map { (it as Number).toDouble() }
                    require(ws.size == columns.size && ws.all { it.isFinite() && it > 0 })
                    val cw = ws.map { (width * it / ws.sum()).toFloat() }
                    style(9.5f)
                    val intro = paragraphs.sumOf { (wrap(it, width).size * 13.3f + 5f).toDouble() }.toFloat()
                    style(9f, true)
                    val header = columns.mapIndexed { c, s -> wrap(s, cw[c] - 14f).size }.max() * 12f + 14f
                    style(9f)
                    val first = rows.first().mapIndexed { c, s -> wrap(s, cw[c] - 14f).size }.max() * 12f + 14f
                    space(min(700f, 40f + intro + header + min(first, 150f)))
                }
                sectionTitle(name)
                for (s in paragraphs) paragraph(s, 9.5f, false, muted)
                if (rows.isEmpty() || columns.isEmpty()) continue
                val rawWeights = (section["weights"] as? List<*>) ?: emptyList<Any>()
                val weights = if (rawWeights.isEmpty()) columns.map { 1.0 }
                    else rawWeights.map { (it as Number).toDouble().also { v -> require(v.isFinite() && v > 0) } }
                require(weights.size == columns.size)
                val widths = weights.map { (width * it / weights.sum()).toFloat() }
                val bars = (section["barColumns"] as? List<*>)?.map { (it as Number).toInt() } ?: emptyList()
                val barMax = (section["barMaximum"] as? Number)?.toDouble()
                val maxima = columns.indices.map { c -> barMax ?: rows.maxOfOrNull { row ->
                    row[c].replace("%", "").toDoubleOrNull()?.takeIf { it.isFinite() } ?: 0.0
                }?.coerceAtLeast(1.0) ?: 1.0 }
                fun tableHeader(continued: Boolean = false) {
                    if (continued) { y += 2f; paragraph("$name (continued)", 11f, true, purple) }
                    style(9f, true)
                    val cells = columns.mapIndexed { c, s -> wrap(s, widths[c] - 14f) }
                    val h = cells.maxOf { it.size } * 12f + 14f
                    space(h + 24f)
                    paint.color = Color.rgb(237, 231, 251)
                    page!!.canvas.drawRect(left, y, left + width, y + h, paint)
                    var x = left
                    for ((c, cell) in cells.withIndex()) {
                        style(9f, true)
                        cell.forEachIndexed { n, s -> draw(s, x + 7f, y + 16f + n * 12f) }
                        x += widths[c]
                    }
                    y += h
                }
                tableHeader()
                for ((index, row) in rows.withIndex()) {
                    check(active()); style(9f)
                    val cells = row.mapIndexed { c, s -> wrap(s, widths[c] - 14f) }
                    val lines = cells.maxOf { it.size }
                    val fullHeight = lines * 12f + 14f
                    if (fullHeight < 620f && y + fullHeight > bottom) { finishPage(); startPage(); tableHeader(true) }
                    var offset = 0
                    while (offset < lines) {
                        val available = floor((bottom - y - 14f) / 12f).toInt()
                        if (available < 1) { finishPage(); startPage(); tableHeader(true); continue }
                        val count = min(lines - offset, available)
                        val height = count * 12f + 14f
                        paint.color = if (index % 2 == 0) Color.WHITE else Color.rgb(250, 249, 252)
                        page!!.canvas.drawRect(left, y, left + width, y + height, paint)
                        var x = left
                        for ((c, cell) in cells.withIndex()) {
                            val numeric = row[c].replace("%", "").toDoubleOrNull()
                            if (offset == 0 && bars.contains(c) && numeric != null && numeric.isFinite() && numeric > 0) {
                                paint.color = if (c == 2 && columns.size == 4) Color.rgb(253, 240, 214) else Color.rgb(237, 231, 251)
                                val ratio = (numeric / maxima[c]).coerceIn(0.0, 1.0).toFloat()
                                page!!.canvas.drawRect(x + 4f, y + 4f, x + 4f + (widths[c] - 8f) * ratio, y + height - 4f, paint)
                            }
                            style(9f)
                            val segment = cell.drop(offset).take(count)
                            if (c == 0 && offset > 0 && segment.isEmpty()) {
                                style(8f, false, muted); draw("Row continued", x + 7f, y + 16f)
                            } else segment.forEachIndexed { n, s -> draw(s, x + 7f, y + 16f + n * 12f) }
                            x += widths[c]
                        }
                        paint.color = line; page!!.canvas.drawRect(left, y + height - .6f, left + width, y + height, paint)
                        y += height; offset += count
                        if (offset < lines) { finishPage(); startPage(); tableHeader(true) }
                    }
                }
                y += 10f
            }
            finishPage(); check(active()); write(pdf)
        } finally { pdf.close() }
    }
}
