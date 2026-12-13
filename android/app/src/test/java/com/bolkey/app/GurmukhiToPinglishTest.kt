package com.bolkey.app

import com.bolkey.app.text.GurmukhiToPinglish
import org.json.JSONArray
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File

class GurmukhiToPinglishTest {

    @Test
    fun passesAllSharedTestVectors() {
        val candidates = listOf(
            File("../shared/pinglish_test_vectors.json"),
            File("../../shared/pinglish_test_vectors.json"),
            File("shared/pinglish_test_vectors.json"),
        )
        val file = candidates.firstOrNull { it.exists() }
            ?: error("Could not locate shared/pinglish_test_vectors.json from ${File(".").absolutePath}")

        val vectors = JSONArray(file.readText())
        assertTrue("Expected non-empty test vectors", vectors.length() > 0)

        for (i in 0 until vectors.length()) {
            val obj = vectors.getJSONObject(i)
            val name = obj.getString("name")
            val input = obj.getString("input")
            val expected = obj.getString("expected")
            val actual = GurmukhiToPinglish.convert(input)
            assertEquals("Mismatch on vector '$name' ($input)", expected, actual)
        }
    }

    @Test
    fun detectsGurmukhiScriptCorrectly() {
        assertTrue(GurmukhiToPinglish.containsGurmukhi("ਪੰਜਾਬੀ"))
        assertTrue(GurmukhiToPinglish.containsGurmukhi("hello ਪੰਜਾਬ"))
        assertFalse(GurmukhiToPinglish.containsGurmukhi("hello world 123"))
    }

    @Test
    fun handlesDecomposedNuktaConsonants() {
        // ਜ + ਼ (decomposed) == ਜ਼
        val decomposed = "\u0A1C\u0A3C\u0A30\u0A42\u0A30"
        assertEquals("zaroor", GurmukhiToPinglish.convert(decomposed))
    }
}
