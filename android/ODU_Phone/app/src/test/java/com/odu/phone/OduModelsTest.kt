package com.odu.phone

import com.odu.phone.data.CallDirection
import com.odu.phone.data.OduConfig
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Test

class OduModelsTest {
    @Test
    fun defaultConfigMatchesOduLan() {
        val cfg = OduConfig()
        assertEquals("192.168.0.1", cfg.host)
        assertEquals(5060, cfg.sipPort)
        assertEquals("1001", cfg.extension)
        assertFalse(cfg.useHttpsApi)
    }

    @Test
    fun callDirectionEnumValues() {
        assertEquals(3, CallDirection.values().size)
    }
}
