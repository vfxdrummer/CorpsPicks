package com.timios.corpspicks.core

import kotlinx.serialization.json.*

/** Small helpers for reading the server's JSON. A missing or mistyped field throws, which callers treat as a bad reply. */
internal val JsonElement.obj get() = jsonObject
internal fun JsonObject.text(key: String) = getValue(key).jsonPrimitive.content
internal fun JsonObject.textOrNull(key: String) = (get(key) as? JsonPrimitive)?.contentOrNull
internal fun JsonObject.int(key: String) = getValue(key).jsonPrimitive.int
internal fun JsonObject.intOrNull(key: String) = (get(key) as? JsonPrimitive)?.intOrNull
internal fun JsonObject.flag(key: String) = getValue(key).jsonPrimitive.boolean
internal fun JsonObject.list(key: String) = getValue(key).jsonArray

internal fun JsonElement.toStrings() = jsonArray.map { it.jsonPrimitive.content }
internal fun JsonElement.toScores() = jsonObject.mapValues { it.value.jsonPrimitive.double }
internal fun Collection<String>.toJson() = JsonArray(map(::JsonPrimitive))
internal fun Map<String, Double>.toJson() = JsonObject(mapValues { JsonPrimitive(it.value) })
internal fun arguments(vararg pairs: Pair<String, String?>) =
    JsonObject(pairs.mapNotNull { (key, value) -> value?.let { key to JsonPrimitive(it) } }.toMap())
