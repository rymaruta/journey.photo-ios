#!/usr/bin/env python3
"""`hang-sample.sh`（UI テストで前のアプリを閉じられないときの見張り）の回帰テスト。macOS/Xcode 不要。

2026-11-21（run 1677・1683 の調べ）: 「Failed to terminate」で2回落ちたのに見張りが1行も出さず、
見張りが動いていなかったのか、アプリが先に消えていたのかを見分けられなかった。
見張りが「始めた」「閉じると言われた」「N 秒で残っている／消えていた」「積み」「XCTest が閉じられなかった pid」の行を
必ず出すことを、偽の `sample` と本物の待つだけのプロセスで確かめる。行の形は run 1683 のログの行そのもの。"""
import os
import pathlib
import shutil
import subprocess
import tempfile
import time
import unittest

SCRIPT = pathlib.Path(__file__).with_name("hang-sample.sh")


class HangSampleTests(unittest.TestCase):

    def setUp(self):
        self.dir = tempfile.TemporaryDirectory()
        d = pathlib.Path(self.dir.name)
        self.log = d / "xcodebuild-full.log"
        self.log.write_text("")
        # 偽の sample: 引数の -file の先に、sample の形の主スレッドの積みを書く
        self.tool = d / "fake-sample"
        self.tool.write_text(
            "#!/bin/bash\n"
            'out=""; while [ $# -gt 0 ]; do [ "$1" = -file ] && out="$2"; shift; done\n'
            'printf "Call graph:\\n    2370 Thread_4385905   DispatchQueue_1: com.apple.main-thread  (serial)\\n'
            '    + 2370 start  (in dyld_sim)\\n    +   2370 VisitedMapModel.persist()  (in JourneyPhoto.debug.dylib)\\n" > "$out"\n')
        self.tool.chmod(0o755)
        self.app = subprocess.Popen(["sleep", "61.5"])
        self.gone_mark = d / "last-gone"
        env = dict(os.environ, HANG_SAMPLE_GONE_MARK=str(self.gone_mark), HANG_SAMPLE_TOOL=str(self.tool), HANG_SAMPLE_CHECKS="1 2", HANG_SAMPLE_AT="2",
                   HANG_SAMPLE_APP_PATTERN="sleep 61.5")
        self.watcher = subprocess.Popen(["bash", str(SCRIPT), str(self.log)], env=env,
                                        stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True,
                                        start_new_session=True)
        self.wait_for("見張りを始めた")

    def tearDown(self):
        self.app.kill()
        try:
            os.killpg(self.watcher.pid, 9)
        except ProcessLookupError:
            pass
        self.watcher.wait()
        self.dir.cleanup()

    def append(self, line):
        with self.log.open("a") as f:
            f.write(line + "\n")

    def wait_for(self, text, timeout=10):
        deadline = time.time() + timeout
        while time.time() < deadline:
            if text in self.log.read_text():
                return
            time.sleep(0.1)
        self.fail(f"見張りが「{text}」を出さない:\n{self.log.read_text()}")

    def test_stuck_app_gets_states_and_main_thread_stack(self):
        self.append(f"2026-11-21T19:56:13.6699790Z     t =     0.94s         Terminate com.journeyphoto.JourneyPhoto.staging:{self.app.pid}")
        self.wait_for(f"measured [hang-sample] pid={self.app.pid} 閉じると言われた")
        self.wait_for(f"pid={self.app.pid} 1s の時点で残っている")
        self.wait_for("measured [hang-sample] main     + 2370 start")
        self.wait_for("VisitedMapModel.persist()")
        self.wait_for("measured [hang-sample] thread     2370 Thread_4385905")
        # 全部のスレッドの上の段も出す（札 #681・閉じるのが遅いときの姿）
        self.wait_for("measured [hang-sample] thread     +   2370 VisitedMapModel.persist()")
        self.wait_for(f"pid={self.app.pid} 閉じると言われて 2 秒たっても残っている。積みを取る（全部のスレッド）")

    def test_app_that_already_exited_is_reported_as_gone(self):
        pid = self.app.pid
        self.app.kill()
        self.app.wait()
        self.append(f"    t =     0.26s         Terminate com.journeyphoto.JourneyPhoto.staging:{pid}")
        self.wait_for(f"pid={pid} 1s の時点で消えていた")
        self.wait_for("閉じると言われてから消えるまで ")
        # 次の起動まで（札 #681）
        self.append("    t =     1.47s     Launch com.journeyphoto.JourneyPhoto.staging")
        self.wait_for("measured [hang-sample] 次の起動: 前のアプリが消えてから ")
        log = self.log.read_text()
        self.assertNotIn(f"pid={pid} 閉じると言われて", log, "消えたアプリの積みを取りに行った")

    def test_redraw_loop_takes_the_background_graph_threads(self):
        """描き直しの輪の行で積みを取り、主スレッドの外で AttributeGraph の仕事をしている糸だけを `graph` の行に出す"""
        self.tool.write_text(
            "#!/bin/bash\n"
            'out=""; while [ $# -gt 0 ]; do [ "$1" = -file ] && out="$2"; shift; done\n'
            'cat > "$out" <<SAMPLE\nCall graph:\n'
            "    10 Thread_1   DispatchQueue_1: com.apple.main-thread  (serial)\n    + 10 AG::Graph::update  (in AttributeGraph)\n"
            "    10 Thread_2: placeList.starve\n    + 10 closure  (in JourneyPhoto)\n"
            "    10 Thread_3   DispatchQueue_9: com.apple.root.utility-qos  (concurrent)\n"
            "    + 10 AG::LayoutDescriptor::make_layout  (in AttributeGraph)\nSAMPLE\n")
        self.append(f"measured [placeLoop] 輪を見つけた 周=3 pid={self.app.pid}")
        self.wait_for("measured [hang-sample] graph     + 10 AG::LayoutDescriptor::make_layout")
        self.wait_for("measured [hang-sample] graph     10 Thread_3")
        text = self.log.read_text()
        self.assertIn(f"pid={self.app.pid} 描き直しの輪", text)
        self.assertNotIn("graph     10 Thread_2", text)
        self.assertNotIn("graph     + 10 AG::Graph::update", text)

    def test_failed_to_terminate_line_says_whether_the_pid_is_still_there(self):
        self.append("/Users/runner/work/journey.photo-ios/journey.photo-ios/UITests/JourneyPhotoUITests/SmokeTests.swift:109: "
                    "error: -[JourneyPhotoUITests.SmokeTests testHeaderIconHitAreaReachesBeyondTheDrawnBox] : "
                    f"Failed to terminate com.journeyphoto.JourneyPhoto.staging:{self.app.pid}: Failed to terminate "
                    "com.journeyphoto.JourneyPhoto.staging:0")
        self.wait_for(f"XCTest が閉じられなかった pid={self.app.pid} はまだ残っている")
        self.assertNotIn("閉じると言われた", self.log.read_text(), "「Failed to terminate」を閉じる合図と取り違えた")

    def test_idle_timeout_takes_the_stack_of_the_running_app(self):
        # run 1691 の行そのもの（グループの詳しい画面を開いたあと、主スレッドが返らなかった）
        self.append("    t =   127.43s         App event loop idle notification not received, will attempt to continue.")
        self.wait_for(f"pid={self.app.pid} 主スレッドが返らない（idle にならない）。積みを取る")
        self.wait_for("VisitedMapModel.persist()")
        # 同じアプリは1回だけ
        self.append("    t =   187.43s         App event loop idle notification not received, will attempt to continue.")
        time.sleep(1)
        self.assertEqual(self.log.read_text().count("主スレッドが返らない"), 1)

    def test_animation_timeout_also_takes_the_stack(self):
        # 札 #776・run 1944 の行そのもの（見本の地図のタブを押したあと、主スレッドが 8 分返らなかった）
        self.append("    t =    84.47s App animations complete notification not received, will attempt to continue.")
        self.wait_for(f"pid={self.app.pid} 主スレッドが返らない（idle にならない）。積みを取る")
        self.wait_for("VisitedMapModel.persist()")


class HangSampleRunningAppTests(unittest.TestCase):
    """札 #776: 試験の途中のアプリに lldb を付けると、付いている間アプリが止まって試験が落ちる（run 1172）"""

    def run_with_failing_sample(self, line, wait, slow_tail=False):
        with tempfile.TemporaryDirectory() as name:
            d = pathlib.Path(name)
            log = d / "xcodebuild-full.log"
            log.write_text("")
            tool = d / "failing-sample"
            tool.write_text("#!/bin/bash\nexit 1\n")
            xcrun = d / "xcrun"
            xcrun.write_text(f"#!/bin/bash\necho called >> {d}/lldb-called\n")
            for f in (tool, xcrun):
                f.chmod(0o755)
            if slow_tail:
                tail = d / "tail"
                tail.write_text(f'#!/bin/bash\nsleep 1.5\nexec {shutil.which("tail")} "$@"\n')
                tail.chmod(0o755)
            app = subprocess.Popen(["sleep", "63.5"])
            # /tmp の前の回の控えに当たらないように消しておく（中身があると sample が取れた扱いになる）
            pathlib.Path(f"/tmp/hang-{app.pid}.txt").unlink(missing_ok=True)
            env = dict(os.environ, HANG_SAMPLE_TOOL=str(tool), HANG_SAMPLE_APP_PATTERN="sleep 63.5",
                       HANG_SAMPLE_CHECKS="1", HANG_SAMPLE_AT="1",
                       HANG_SAMPLE_GONE_MARK=str(d / "last-gone"), PATH=f"{d}:{os.environ['PATH']}")
            watcher = subprocess.Popen(["bash", str(SCRIPT), str(log)], env=env, stdout=subprocess.PIPE,
                                       stderr=subprocess.STDOUT, text=True, start_new_session=True)
            try:
                for text, extra in (("見張りを始めた", line.format(pid=app.pid) + "\n"), (wait, "")):
                    deadline = time.time() + 10
                    while text not in log.read_text() and time.time() < deadline:
                        time.sleep(0.1)
                    self.assertIn(text, log.read_text())
                    with log.open("a") as f:
                        f.write(extra)
                time.sleep(0.5)
                return (d / "lldb-called").exists(), log.read_text()
            finally:
                app.kill()
                app.wait()
                try:
                    os.killpg(watcher.pid, 9)
                except ProcessLookupError:
                    pass
                watcher.wait()

    def test_running_app_never_gets_lldb(self):
        called, text = self.run_with_failing_sample(
            "    t =   127.43s         App event loop idle notification not received, will attempt to continue.",
            "試験の途中なので lldb は付けない")
        self.assertFalse(called, "試験の途中のアプリに lldb を付けた")
        # 経過時間と CPU 時間を取り違えないよう、名前を付けて両方出す
        self.assertRegex(text, r"起動から \S+ CPU時間 \S+ RSS \d+KB")

    def test_app_being_closed_still_gets_lldb(self):
        called, _ = self.run_with_failing_sample(
            "    t =     0.94s         Terminate com.journeyphoto.JourneyPhoto.staging:{pid}", "lldb でも取れない")
        self.assertTrue(called)

    def test_line_right_after_the_start_is_not_lost_when_tail_opens_late(self):
        """混んだ台では tail がログを開くのが遅れる。「見張りを始めた」の直後の行を取りこぼさないこと（#1078 の赤）"""
        called, _ = self.run_with_failing_sample(
            "    t =     0.94s         Terminate com.journeyphoto.JourneyPhoto.staging:{pid}", "lldb でも取れない",
            slow_tail=True)
        self.assertTrue(called)


class HangSampleSlowToolTests(unittest.TestCase):
    """札 #776: CI の Mac では sample が 10 秒で終わらず（run 1944・1958 の終わりの値 137）、積みが一度も取れなかった。
    既定の上限で、10 秒より遅い sample の積みも取れること"""

    def test_sample_slower_than_ten_seconds_still_gives_the_stack(self):
        with tempfile.TemporaryDirectory() as name:
            d = pathlib.Path(name)
            log = d / "xcodebuild-full.log"
            log.write_text("")
            tool = d / "slow-sample"
            tool.write_text(
                "#!/bin/bash\n"
                'out=""; while [ $# -gt 0 ]; do [ "$1" = -file ] && out="$2"; shift; done\n'
                "sleep 12\n"
                'printf "Call graph:\\n    10 Thread_1   DispatchQueue_1: com.apple.main-thread  (serial)\\n'
                '    + 10 SlowFrame.run()  (in JourneyPhoto.debug.dylib)\\n" > "$out"\n')
            tool.chmod(0o755)
            app = subprocess.Popen(["sleep", "62.5"])
            env = dict(os.environ, HANG_SAMPLE_TOOL=str(tool), HANG_SAMPLE_APP_PATTERN="sleep 62.5",
                       HANG_SAMPLE_GONE_MARK=str(d / "last-gone"))
            env.pop("HANG_SAMPLE_LIMIT", None)
            watcher = subprocess.Popen(["bash", str(SCRIPT), str(log)], env=env, stdout=subprocess.PIPE,
                                       stderr=subprocess.STDOUT, text=True, start_new_session=True)
            try:
                deadline = time.time() + 10
                while "見張りを始めた" not in log.read_text() and time.time() < deadline:
                    time.sleep(0.1)
                with log.open("a") as f:
                    f.write("    t =    97.34s         App event loop idle notification not received, will attempt to continue.\n")
                deadline = time.time() + 25
                while "SlowFrame.run()" not in log.read_text() and time.time() < deadline:
                    time.sleep(0.2)
                text = log.read_text()
                self.assertIn("SlowFrame.run()", text, f"10 秒より遅い sample の積みが出ない:\n{text}")
                self.assertNotIn("Broken pipe", text)
            finally:
                app.kill()
                try:
                    os.killpg(watcher.pid, 9)
                except ProcessLookupError:
                    pass
                watcher.wait()


if __name__ == "__main__":
    unittest.main()
