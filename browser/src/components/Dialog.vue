<script setup>
// Shows what ask() (dialog.js) asked: a question with OK/Cancel, or a name to type.
import { nextTick, ref, watch } from 'vue'
import { answer, dialog } from '../dialog.js'

const input = ref(null)
watch(dialog, async (d) => {
  if (d?.value === null) return
  await nextTick()
  input.value?.select()
})
</script>

<template>
  <div v-if="dialog" class="scrim" @click.self="answer(false)" @keydown.esc="answer(false)">
    <form class="dialog" @submit.prevent="answer(true)">
      <h3>{{ dialog.title }}</h3>
      <p v-if="dialog.text" class="dim">{{ dialog.text }}</p>
      <input v-if="dialog.value !== null" ref="input" v-model="dialog.value" :type="dialog.secret ? 'password' : 'text'" :inputmode="dialog.secret ? 'numeric' : null" autocomplete="off" autofocus />
      <div class="actions">
        <button type="button" class="btn ghost" @click="answer(false)">Cancel</button>
        <button class="btn" :class="{ danger: dialog.danger }" autofocus>{{ dialog.ok }}</button>
      </div>
    </form>
  </div>
</template>
