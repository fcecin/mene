// mene::Panel tests from inline raw-table apps.

#include "test_framework.hpp"
#include "mene/mene.hpp"
#include "mene_json.hpp"

#include <string>
#include <vector>

// Counter app: table model (the contract both runtimes enforce: update returns a
// model table or nil); update increments; view emits a card with the count.
static const char* kCounterApp =
  "return {\n"
  "  model = { n = 0 },\n"
  "  view = function(m) return { 'card', { title = 'count' }, m.n } end,\n"
  "  update = function(ev, m)\n"
  "    if ev.on == 'inc' then m.n = m.n + 1 end\n"
  "    if ev.on == 'add' then m.n = m.n + (ev.value or 0) end\n"
  "    return m\n"
  "  end,\n"
  "}\n";

TEST(panel_render_initial) {
  mene::Panel p = mene::Panel::fromString(kCounterApp, "counter");
  std::string frame = p.render();
  CHECK_EQ(frame,
           std::string("{\"type\":\"render\",\"tree\":[\"card\",{\"title\":\"count\"},0]}"));
}

TEST(panel_dispatch_mutates_model) {
  mene::Panel p = mene::Panel::fromString(kCounterApp, "counter");
  std::string f1 = p.dispatch("{\"on\":\"inc\",\"value\":null}");
  CHECK_EQ(f1,
           std::string("{\"type\":\"render\",\"tree\":[\"card\",{\"title\":\"count\"},1]}"));
  // Model persists across dispatches.
  std::string f2 = p.dispatch("{\"on\":\"inc\",\"value\":null}");
  CHECK_EQ(f2,
           std::string("{\"type\":\"render\",\"tree\":[\"card\",{\"title\":\"count\"},2]}"));
}

TEST(panel_dispatch_uses_event_value) {
  mene::Panel p = mene::Panel::fromString(kCounterApp, "counter");
  std::string f = p.dispatch("{\"on\":\"add\",\"value\":10}");
  CHECK_EQ(f,
           std::string("{\"type\":\"render\",\"tree\":[\"card\",{\"title\":\"count\"},10]}"));
}

TEST(panel_view_throws_yields_toast) {
  const char* app =
    "return {\n"
    "  model = 0,\n"
    "  view = function(m) error('boom in view') end,\n"
    "  update = function(ev, m) return m end,\n"
    "}\n";
  mene::Panel p = mene::Panel::fromString(app, "thrower");
  std::string frame = p.render();
  // A throwing view yields a toast frame, not a crash.
  mene::json::Json j = mene::json::parse(frame);
  CHECK_EQ(j.find("type")->s, std::string("toast"));
  CHECK_EQ(j.find("level")->s, std::string("error"));
  CHECK(j.find("text") != nullptr);
  CHECK(j.find("text")->s.find("boom in view") != std::string::npos);
  // lastError reflects the error.
  CHECK(p.lastError().find("boom in view") != std::string::npos);
}

TEST(panel_update_throws_yields_toast) {
  const char* app =
    "return {\n"
    "  model = 0,\n"
    "  view = function(m) return { 'card', m } end,\n"
    "  update = function(ev, m) error('boom in update') end,\n"
    "}\n";
  mene::Panel p = mene::Panel::fromString(app, "thrower");
  std::string frame = p.dispatch("{\"on\":\"x\",\"value\":null}");
  mene::json::Json j = mene::json::parse(frame);
  CHECK_EQ(j.find("type")->s, std::string("toast"));
  CHECK(j.find("text")->s.find("boom in update") != std::string::npos);
}

TEST(panel_update_non_table_return_yields_toast) {
  // update returning a non-nil, non-table value is rejected before it corrupts
  // app.model (same rule as the Lua-side App:dispatch); the model is kept.
  const char* app =
    "return {\n"
    "  model = 7,\n"
    "  view = function(m) return { 'card', m } end,\n"
    "  update = function(ev, m) return 42 end,\n"
    "}\n";
  mene::Panel p = mene::Panel::fromString(app, "badreturn");
  std::string frame = p.dispatch("{\"on\":\"x\",\"value\":null}");
  mene::json::Json j = mene::json::parse(frame);
  CHECK_EQ(j.find("type")->s, std::string("toast"));
  CHECK(j.find("text")->s.find("must return a model table") != std::string::npos);
  // The old model survives: a fresh render still shows it.
  CHECK(p.render().find("7") != std::string::npos);
}

TEST(panel_bad_event_json_yields_toast) {
  mene::Panel p = mene::Panel::fromString(kCounterApp, "counter");
  std::string frame = p.dispatch("{ this is not json");
  mene::json::Json j = mene::json::parse(frame);
  CHECK_EQ(j.find("type")->s, std::string("toast"));
}

TEST(panel_bad_chunk_throws) {
  // A broken chunk throws mene::Error at load; not a toast.
  CHECK_THROWS(mene::Panel::fromString("return {{{ broken", "bad"), mene::Error);
}

TEST(panel_missing_view_throws) {
  CHECK_THROWS(
      mene::Panel::fromString("return { model = 1, update = function() end }", "novw"),
      mene::Error);
}

TEST(panel_tick_pushes_on_change) {
  // on_tick reporting changed=true pushes a render each tick.
  const char* app =
    "return {\n"
    "  model = { n = 0 },\n"
    "  view = function(m) return { 'stat', { label='n', value=m.n } } end,\n"
    "  update = function(ev, m) return m end,\n"
    "  on_tick = function(m) m.n = m.n + 1; return m, true end,\n"
    "}\n";
  mene::Panel p = mene::Panel::fromString(app, "ticker");
  std::vector<std::string> pushes;
  p.onPush([&](const std::string& f) { pushes.push_back(f); });

  p.tick();
  p.tick();
  CHECK_EQ(pushes.size(), size_t(2));
  if (pushes.size() == 2) {
    CHECK_EQ(pushes[0],
             std::string("{\"type\":\"render\",\"tree\":[\"stat\",{\"label\":\"n\",\"value\":1}]}"));
    CHECK_EQ(pushes[1],
             std::string("{\"type\":\"render\",\"tree\":[\"stat\",{\"label\":\"n\",\"value\":2}]}"));
  }
}

TEST(panel_tick_no_change_no_push) {
  // on_tick reporting changed=false pushes nothing.
  const char* app =
    "return {\n"
    "  model = 0,\n"
    "  view = function(m) return { 'text', m } end,\n"
    "  update = function(ev, m) return m end,\n"
    "  on_tick = function(m) return m, false end,\n"
    "}\n";
  mene::Panel p = mene::Panel::fromString(app, "ticker");
  int calls = 0;
  p.onPush([&](const std::string&) { ++calls; });
  p.tick();
  p.tick();
  CHECK_EQ(calls, 0);
}

TEST(panel_no_on_tick_is_safe) {
  // With no on_tick, tick() is a no-op and pushes nothing.
  mene::Panel p = mene::Panel::fromString(kCounterApp, "counter");
  int calls = 0;
  p.onPush([&](const std::string&) { ++calls; });
  p.tick();
  CHECK_EQ(calls, 0);
}

TEST(panel_host_push_from_lua) {
  // __mene_host_push with a tree table is wrapped into a render frame and delivered to onPush.
  const char* app =
    "return {\n"
    "  model = 0,\n"
    "  view = function(m) return { 'text', m } end,\n"
    "  update = function(ev, m)\n"
    "    if __mene_host_push then __mene_host_push({ 'badge', 'live' }) end\n"
    "  end,\n"
    "}\n";
  mene::Panel p = mene::Panel::fromString(app, "pusher");
  std::vector<std::string> pushes;
  p.onPush([&](const std::string& f) { pushes.push_back(f); });
  // dispatch triggers update, which calls host_push, then returns the render.
  std::string ret = p.dispatch("{\"on\":\"go\",\"value\":null}");
  // The push happened during update.
  CHECK_EQ(pushes.size(), size_t(1));
  if (!pushes.empty()) {
    CHECK_EQ(pushes[0],
             std::string("{\"type\":\"render\",\"tree\":[\"badge\",\"live\"]}"));
  }
  // dispatch's return is the post-update render.
  CHECK_EQ(ret, std::string("{\"type\":\"render\",\"tree\":[\"text\",0]}"));
}

TEST(panel_host_push_string_tree) {
  // __mene_host_push with a string (already-encoded tree) is wrapped as-is.
  const char* app =
    "return {\n"
    "  model = 0,\n"
    "  view = function(m) return { 'text', m } end,\n"
    "  update = function(ev, m)\n"
    "    __mene_host_push('[\\'code\\',\\'x\\']')\n"
    "  end,\n"
    "}\n";
  // The bridge treats a string as opaque tree-JSON and wraps it; app2 uses a valid tree.
  const char* app2 =
    "return {\n"
    "  model = 0,\n"
    "  view = function(m) return { 'text', m } end,\n"
    "  update = function(ev, m)\n"
    "    __mene_host_push('[\"code\",\"x\"]')\n"
    "  end,\n"
    "}\n";
  (void)app;
  mene::Panel p = mene::Panel::fromString(app2, "pusher2");
  std::vector<std::string> pushes;
  p.onPush([&](const std::string& f) { pushes.push_back(f); });
  p.dispatch("{\"on\":\"go\",\"value\":null}");
  CHECK_EQ(pushes.size(), size_t(1));
  if (!pushes.empty()) {
    CHECK_EQ(pushes[0], std::string("{\"type\":\"render\",\"tree\":[\"code\",\"x\"]}"));
  }
}

TEST(panel_update_in_place_mutation) {
  // An update that mutates the model in place and returns nil still takes effect.
  const char* app =
    "return {\n"
    "  model = { n = 5 },\n"
    "  view = function(m) return { 'text', m.n } end,\n"
    "  update = function(ev, m) m.n = m.n + 1 end,\n"  // returns nil
    "}\n";
  mene::Panel p = mene::Panel::fromString(app, "mut");
  std::string f = p.dispatch("{\"on\":\"inc\",\"value\":null}");
  CHECK_EQ(f, std::string("{\"type\":\"render\",\"tree\":[\"text\",6]}"));
}
