import com.rapidnet.rapidnet.CaptureSize

/** Exercises the actual Android sizing code on the JVM without a phone. */
fun main() {
    val cases = listOf(
        listOf(720, 1612, 720, 720, 1612), // Actual connected Moto display.
        listOf(1612, 720, 720, 1612, 720),
        listOf(720, 1600, 720, 720, 1600), // Other tall screens stay at 720p.
        listOf(1600, 720, 720, 1600, 720),
        listOf(1080, 1920, 720, 720, 1280), // 16:9 portrait and landscape.
        listOf(1920, 1080, 720, 1280, 720),
        listOf(1080, 2400, 720, 720, 1600), // Taller display keeps all content.
        listOf(2560, 1440, 720, 1280, 720),
        listOf(3840, 2160, 720, 1280, 720),
        listOf(1000, 1000, 720, 720, 720), // Selected square app window.
        listOf(360, 640, 720, 360, 640), // No artificial upscale.
        listOf(720, 1600, 480, 480, 1067),
        listOf(1600, 720, 480, 1067, 480),
        listOf(1440, 3200, 0, 1440, 3200), // Native size.
    )
    for ((width, height, edge, expectedWidth, expectedHeight) in cases) {
        val actual = CaptureSize.forSource(width, height, edge)
        check(actual == Pair(expectedWidth, expectedHeight)) {
            "$width x $height, target $edge: $actual, expected $expectedWidth x $expectedHeight"
        }
    }
    check(runCatching { CaptureSize.forSource(0, 1600, 720) }.isFailure)
    check(runCatching { CaptureSize.forSource(720, 1600, -1) }.isFailure)
    println("PASS: ${cases.size} real capture sizes, portrait/landscape, native, no upscale, invalid dimensions")
}
