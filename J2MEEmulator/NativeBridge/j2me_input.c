//
// j2me_input.c — Event-driven, thread-safe input bridge between iOS and miniJVM
//
// Uses pthread_cond_timedwait so Display.runEventLoop() sleeps at 0% CPU when idle
// and wakes with 0ms latency the instant a touch, key, repaint, or stop event arrives.
//

#include "j2me_input.h"
#include "jvm_bridge.h"
#include "jvm.h"
#include "jvm_util.h"
#include <stdio.h>
#include <pthread.h>
#include <sys/time.h>
#include <errno.h>

// ============================================================
// Per-slot ring buffers + condition variables
// ============================================================

#define SLOT_INPUT_QUEUE_SIZE 128
#define SLOT_INPUT_QUEUE_MASK (SLOT_INPUT_QUEUE_SIZE - 1)

typedef struct {
    int type;
    int x, y;
    int keyCode;
} InputEvent;

typedef struct {
    InputEvent events[SLOT_INPUT_QUEUE_SIZE];
    int write_pos;
    int read_pos;
} SlotInputQueue;

static SlotInputQueue g_slot_queues[JVM_BRIDGE_MAX_SLOTS];
static pthread_mutex_t g_input_lock = PTHREAD_MUTEX_INITIALIZER;
static pthread_cond_t g_input_cond = PTHREAD_COND_INITIALIZER;
static pthread_cond_t g_slot_cond[JVM_BRIDGE_MAX_SLOTS];
static pthread_once_t g_slot_cond_once = PTHREAD_ONCE_INIT;

static void init_slot_conds(void) {
    for (int i = 0; i < JVM_BRIDGE_MAX_SLOTS; i++) {
        pthread_cond_init(&g_slot_cond[i], NULL);
    }
}

static int g_canvas_width = 240;
static int g_canvas_height = 320;

void j2me_input_set_canvas_size(int width, int height) {
    g_canvas_width = width;
    g_canvas_height = height;
}

static void enqueue_event_for_slot(int slot, int type, int x, int y, int keyCode) {
    if (slot < 0 || slot >= JVM_BRIDGE_MAX_SLOTS) return;
    pthread_once(&g_slot_cond_once, init_slot_conds);
    pthread_mutex_lock(&g_input_lock);
    SlotInputQueue *q = &g_slot_queues[slot];
    int next = (q->write_pos + 1) & SLOT_INPUT_QUEUE_MASK;
    if (next == q->read_pos) {
        // Queue full: drop oldest event so new input/repaint is never silently lost
        q->read_pos = (q->read_pos + 1) & SLOT_INPUT_QUEUE_MASK;
    }
    q->events[q->write_pos] = (InputEvent){type, x, y, keyCode};
    q->write_pos = next;
    pthread_cond_signal(&g_slot_cond[slot]);
    pthread_mutex_unlock(&g_input_lock);
}

static void enqueue_event(int type, int x, int y, int keyCode) {
    enqueue_event_for_slot(jvm_bridge_get_focused_slot(), type, x, y, keyCode);
}

static int dequeue_event(int slot, InputEvent *out) {
    if (slot < 0 || slot >= JVM_BRIDGE_MAX_SLOTS) return 0;
    int found = 0;
    int isFocused = (slot == jvm_bridge_get_focused_slot());
    pthread_mutex_lock(&g_input_lock);
    SlotInputQueue *q = &g_slot_queues[slot];
    if (q->read_pos != q->write_pos) {
        InputEvent head = q->events[q->read_pos];
        // Focused slot receives all its queued events; non-focused slot still drains FORCE_REPAINT cleanly.
        if (isFocused || head.type == J2ME_INPUT_FORCE_REPAINT) {
            q->read_pos = (q->read_pos + 1) & SLOT_INPUT_QUEUE_MASK;
            *out = head;
            found = 1;
        }
    }
    pthread_mutex_unlock(&g_input_lock);
    return found;
}

// ============================================================
// Public API (called from Swift/main thread)
// ============================================================

void j2me_input_post_touch(int type, int x, int y) {
    if (type < J2ME_INPUT_POINTER_PRESSED || type > J2ME_INPUT_POINTER_RELEASED) {
        return;
    }
    enqueue_event(type, x, y, 0);
}

void j2me_input_post_key(int type, int keyCode) {
    // Safety guard: NEVER allow pointer event types (0..2) via post_key.
    // Previously j2me_input_post_key(0, 0) injected a fake pointerPressed(0, 0)
    // that auto-opened the in-game inventory on every resume/launch!
    if (type <= J2ME_INPUT_POINTER_RELEASED) {
        enqueue_event(J2ME_INPUT_FORCE_REPAINT, 0, 0, 0);
        return;
    }
    enqueue_event(type, 0, 0, keyCode);
}

void j2me_input_post_repaint(void) {
    enqueue_event(J2ME_INPUT_FORCE_REPAINT, 0, 0, 0);
}

void j2me_input_post_repaint_slot(int slot) {
    enqueue_event_for_slot(slot, J2ME_INPUT_FORCE_REPAINT, 0, 0, 0);
}

void j2me_input_wake_all(void) {
    pthread_once(&g_slot_cond_once, init_slot_conds);
    pthread_mutex_lock(&g_input_lock);
    pthread_cond_broadcast(&g_input_cond);
    for (int i = 0; i < JVM_BRIDGE_MAX_SLOTS; i++) {
        pthread_cond_broadcast(&g_slot_cond[i]);
    }
    pthread_mutex_unlock(&g_input_lock);
}

// ============================================================
// Native method: NativeBridge.pollInputEvent() -> int[] or null
// Returns int[4]: {type, x, y, keyCode}
// ============================================================

static s32 n_pollInputEvent(Runtime *runtime, JClass *clazz) {
    JniEnv *env = runtime->jnienv;

    int slot = jvm_bridge_find_jvm_slot(runtime->jvm);
    if (slot < 0 || slot >= JVM_BRIDGE_MAX_SLOTS) {
        env->push_ref(runtime->stack, NULL);
        return RUNTIME_STATUS_NORMAL;
    }

    InputEvent evt;
    if (!dequeue_event(slot, &evt)) {
        env->push_ref(runtime->stack, NULL);
        return RUNTIME_STATUS_NORMAL;
    }

    Instance *arr = jarray_create_by_type_index(runtime, 4, DATATYPE_INT);
    if (!arr) {
        env->push_ref(runtime->stack, NULL);
        return RUNTIME_STATUS_NORMAL;
    }

    s32 *body = (s32 *)arr->arr_body;
    body[0] = evt.type;
    body[1] = evt.x;
    body[2] = evt.y;
    body[3] = evt.keyCode;

    env->push_ref(runtime->stack, arr);
    return RUNTIME_STATUS_NORMAL;
}

// ============================================================
// Native method: NativeBridge.waitForInput(int timeoutMs)
// Blocks cleanly in the kernel until an event arrives, stop is requested,
// or timeoutMs expires — marks thread as blocking so miniJVM GC
// never stalls waiting for this thread!
// ============================================================

static s32 n_waitForInput(Runtime *runtime, JClass *clazz) {
    JniEnv *env = runtime->jnienv;
    s32 timeoutMs = env->localvar_getInt(runtime->localvar, 0);
    if (timeoutMs <= 0) return RUNTIME_STATUS_NORMAL;
    if (timeoutMs > 1000) timeoutMs = 1000;

    int slot = jvm_bridge_find_jvm_slot(runtime->jvm);
    if (slot >= 0 && jvm_bridge_is_slot_stop_requested(slot)) {
        return RUNTIME_STATUS_NORMAL;
    }

    pthread_once(&g_slot_cond_once, init_slot_conds);
    jthread_block_enter(runtime);
    pthread_mutex_lock(&g_input_lock);
    int hasPending = 0;
    if (slot >= 0 && slot < JVM_BRIDGE_MAX_SLOTS) {
        SlotInputQueue *q = &g_slot_queues[slot];
        if (q->read_pos != q->write_pos) {
            int isFocused = (slot == jvm_bridge_get_focused_slot());
            hasPending = isFocused || (q->events[q->read_pos].type == J2ME_INPUT_FORCE_REPAINT);
        }
    }
    if (!hasPending && !(slot >= 0 && jvm_bridge_is_slot_stop_requested(slot))) {
        struct timeval tv;
        gettimeofday(&tv, NULL);
        long long total_usec = (long long)tv.tv_usec + (long long)timeoutMs * 1000LL;
        struct timespec ts;
        ts.tv_sec = tv.tv_sec + (time_t)(total_usec / 1000000LL);
        ts.tv_nsec = (long)((total_usec % 1000000LL) * 1000LL);
        pthread_cond_t *cond = (slot >= 0 && slot < JVM_BRIDGE_MAX_SLOTS) ? &g_slot_cond[slot] : &g_input_cond;
        pthread_cond_timedwait(cond, &g_input_lock, &ts);
    }
    pthread_mutex_unlock(&g_input_lock);
    jthread_block_exit(runtime);

    return RUNTIME_STATUS_NORMAL;
}

// ============================================================
// Native method: NativeBridge.isStopRequested() -> boolean
// ============================================================

static s32 n_isStopRequested(Runtime *runtime, JClass *clazz) {
    int slot = jvm_bridge_get_jvm_slot(runtime->jvm);
    push_int(runtime->stack, jvm_bridge_is_slot_stop_requested(slot) ? 1 : 0);
    return RUNTIME_STATUS_NORMAL;
}

// ============================================================
// Reset (call per-slot on tab close or globally between game sessions)
// ============================================================

void j2me_input_reset_slot(int slot) {
    if (slot < 0 || slot >= JVM_BRIDGE_MAX_SLOTS) return;
    pthread_once(&g_slot_cond_once, init_slot_conds);
    pthread_mutex_lock(&g_input_lock);
    g_slot_queues[slot].write_pos = 0;
    g_slot_queues[slot].read_pos = 0;
    pthread_cond_broadcast(&g_slot_cond[slot]);
    pthread_mutex_unlock(&g_input_lock);
}

void j2me_input_reset(void) {
    pthread_once(&g_slot_cond_once, init_slot_conds);
    pthread_mutex_lock(&g_input_lock);
    for (int i = 0; i < JVM_BRIDGE_MAX_SLOTS; i++) {
        g_slot_queues[i].write_pos = 0;
        g_slot_queues[i].read_pos = 0;
        pthread_cond_broadcast(&g_slot_cond[i]);
    }
    pthread_cond_broadcast(&g_input_cond);
    pthread_mutex_unlock(&g_input_lock);
    printf("[J2ME Input] Per-slot ring buffers reset\n");
}

// ============================================================
// Native method table
// ============================================================

#define CLS "javax/microedition/lcdui/NativeBridge"

static java_native_method j2me_input_methods[] = {
    {CLS, "pollInputEvent", "()[I", n_pollInputEvent},
    {CLS, "waitForInput",   "(I)V", n_waitForInput},
    {CLS, "isStopRequested", "()Z", n_isStopRequested},
};

#undef CLS

void j2me_input_reg_natives(MiniJVM *jvm) {
    native_reg_lib(jvm, j2me_input_methods,
                   sizeof(j2me_input_methods) / sizeof(java_native_method));
    printf("[J2ME Input] Registered %lu native methods\n",
           sizeof(j2me_input_methods) / sizeof(java_native_method));
}
