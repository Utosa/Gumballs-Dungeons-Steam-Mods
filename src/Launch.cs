using System;
using System.Diagnostics;
using System.IO;
using System.Text;
using System.Linq;
using System.Collections.Generic;
using System.Threading;
using System.Text.RegularExpressions;
using System.Windows.Forms;

namespace Workshop {
    internal class Launch {
        internal const string AppId="3112010";
        internal readonly string Run=Guid.NewGuid().ToString("N");
        internal string Journal {get {return Path.Combine(Storage.Logs,Run+".log");}}
        internal string Lua {get {return Path.Combine(Storage.Logs,Run+".lua.log");}}
        internal string Summary="";
        internal Action<string> Notify=delegate {};
        internal Action<string[]> Installed=delegate {};
        internal void Report(string msg) {
            Summary=msg;
            Directory.CreateDirectory(Storage.Logs);
            File.AppendAllText(Journal,DateTime.Now.ToString("yyyy-MM-dd HH:mm:ss.fff")+" ["+Run+"] "+msg+Environment.NewLine,Storage.Utf8);
            Notify(msg);
        }
        static string Quote(string s) {
            var b=new StringBuilder("\"");
            int slashes=0;
            foreach (char c in s) {
                if(c=='\\'){slashes++; continue;}
                b.Append('\\',c=='"'?2*slashes+1:slashes).Append(c);
                slashes=0;
            }
            return b.Append('\\',2*slashes).Append('"').ToString();
        }
        static int[] Pids(string name) {
            var ids=new List<int>();
            foreach(var p in Process.GetProcessesByName(name)) using(p) ids.Add(p.Id);
            return ids.ToArray();
        }
        internal static bool Running() {return Pids("slime").Length!=0;}
        internal static bool SteamRunning() {return Pids("steam").Length!=0;}
        // Only identify this installation. The game and Steam still perform normal
        // initialization and license checks. No persistent app ID or launch option.
        static void ApplyDirectContext(ProcessStartInfo plan) {
            string manifest=Path.GetFullPath(Path.Combine(Storage.Game,"..","..","appmanifest_"+AppId+".acf"));
            if(!File.Exists(manifest)) throw new InvalidDataException("找不到本游戏的 Steam 安装清单，未直启。");
            bool app=false,dir=false;
            foreach(string line in File.ReadLines(manifest)) {
                var m=Regex.Match(line,"^\\s*\"(appid|installdir)\"\\s+\"([^\"]+)\"\\s*$",RegexOptions.IgnoreCase);
                if(!m.Success) continue;
                string value=m.Groups[2].Value;
                if(m.Groups[1].Value.Equals("appid",StringComparison.OrdinalIgnoreCase)) {
                    if(app || value!=AppId) throw new InvalidDataException("Steam 安装清单中的应用 ID 异常。");
                    app=true;
                } else {
                    if(dir || !value.Equals(Path.GetFileName(Storage.Game),StringComparison.OrdinalIgnoreCase))
                        throw new InvalidDataException("Steam 安装清单与游戏目录不一致。");
                    dir=true;
                }
            }
            if(!app || !dir) throw new InvalidDataException("Steam 安装清单缺少应用 ID 或目录。");
            foreach(string key in new[]{"SteamAppId","SteamGameId"}) {
                string inherited=plan.EnvironmentVariables[key];
                if(!String.IsNullOrEmpty(inherited) && inherited!=AppId)
                    throw new InvalidOperationException("当前环境属于其他 Steam 应用，请单独打开管理页。");
                plan.EnvironmentVariables[key]=AppId;
            }
        }
        internal static ProcessStartInfo Plan(string requested,string active,string[] command) {
            Storage.Validate(requested);
            Storage.Validate(active);
            if(active.Any(id=>!requested.Contains(id))) throw new Exception("未选择的模块");
            if(command!=null && (command.Length==0 ||
                !String.Equals(Path.GetFullPath(command[0]),Storage.Exe,StringComparison.OrdinalIgnoreCase) ||
                Environment.GetEnvironmentVariable("SteamAppId")!=AppId))
                throw new Exception("Steam 转交只接受 3112010 和相邻原版 slime.exe。");
            var plan=new ProcessStartInfo(Storage.Exe) {WorkingDirectory=Storage.Game,UseShellExecute=false};
            if (command!=null) plan.Arguments=String.Join(" ",command.Skip(1).Select(Quote));
            else ApplyDirectContext(plan);
            var env=plan.EnvironmentVariables;
            foreach(string k in new[]{"LUA_PATH","LUA_CPATH","LUA_INIT","GAS_DIR","GAS_MODE","GAS_RUN","DT03_RUN",
                                       "GL05_RUN","GL05_REQUESTED","GL05_MODULES"}) env.Remove(k);
            if (active!="") {
                env["LUA_PATH"]="Gumballs_Loader/entry/?.lua;;";
                env["GL05_MODULES"]=active;
                env["GL05_REQUESTED"]=requested;
            }
            return plan;
        }
        internal string[] Marks() {
            if (!File.Exists(Lua)) return new string[0];
            string token="["+Run+"] ";
            using(var f=new FileStream(Lua,FileMode.Open,FileAccess.Read,FileShare.ReadWrite))
            using(var reader=new StreamReader(f,Encoding.UTF8)) {
                return reader.ReadToEnd().Split('\n').Where(s=>s.IndexOf(token,StringComparison.Ordinal)==9)
                    .Select(s=>s.Substring(9+token.Length).TrimEnd('\r')).ToArray();
            }
        }
        internal static string Failure(string[] marks,char id) {
            return marks.FirstOrDefault(m=>m.StartsWith(id+" ") &&
                (m.Contains("FAILED") || m.Contains("ERROR") || m.Contains("DISABLED") || m.Contains("UNCONFIRMED")));
        }
        internal int Finish(string active,int code,int[] others,long elapsedMs) {
            var marks=Marks();
            string message="";
            if(active=="") message=marks.Length==0?"VANILLA 全关，未设置入口":"UNEXPECTED_MARK 全关却检测到入口";
            else if(!marks.Any(m=>m.StartsWith("LUA_ENTRY ")))
                message=others.Length==0?"NO_LUA_MARK 未见本次 Lua 入口，无法确认加载":"NO_LUA_MARK OTHER_PID 发现另一游戏进程，可能已重新拉起，本次标记缺失";
            else if(marks.Count(m=>m.StartsWith("LUA_ENTRY "))!=1 || marks.Count(m=>m=="ORIGINAL_OK")!=1 ||
                !marks.Contains("LOAD_END"))
                message="INCOMPLETE 入口已执行，原版或公共加载未完成 · "+marks.FirstOrDefault(m=>m.Contains("FAILED"));
            else {
                var failures=new List<string>();
                foreach (char id in active) {
                    var problem=Failure(marks,id);
                    if (problem!=null || marks.Count(s=>s==id+" INSTALLED")!=1)
                        failures.Add(problem ?? id+" 未确认安装");
                }
                message=failures.Count==0?"LUA_OK 同次加载已确认 "+active:"PARTIAL 请退出核对 · "+String.Join(" / ",failures);
            }
            // A normal exit of this build can also return 1. Duration is a clue,
            // never proof that Steam initialized or that gameplay was possible.
            if(elapsedMs<2000 && marks.Length==0) message="EARLY_EXIT 进程很快退出 · "+message;
            Report(message+" · "+elapsedMs+" ms · 退出码 "+code);
            return code!=0?code:(message.Contains("VANILLA ") || message.StartsWith("LUA_OK"))?0:2;
        }
        internal int Start(string requested,string confirmed,string[] command) {
            using(var gate=new Mutex(false,@"Local\GumballsLoader05.Launch")) {
                bool held=false;
                try {
                    try {held=gate.WaitOne(0);} catch(AbandonedMutexException) {held=true;}
                    if (!held || Running()) throw new Exception("游戏或启动任务已在运行，请勿重复启动。");
                    var problems=new Dictionary<char,string>();
                    string active=Storage.Check(requested,problems);
                    foreach(var pair in problems) Report("SKIP "+pair.Key+" "+pair.Value);
                    if (active=="" && requested!="" || active!=confirmed)
                        throw new Exception("检查结果变化或无可用模块，请重新检查。");
                    if (active.Contains("A")) Directory.CreateDirectory(Storage.Config);
                    var plan=Plan(requested,active,command);
                    if(active!="") plan.EnvironmentVariables["GL05_RUN"]=Run;
                    Report("LAUNCH_READY source="+(command==null?"direct":"steam")+" steam_pid="+String.Join(",",Pids("steam"))+
                        " context="+(command==null?"manifest":"inherited")+" app="+plan.EnvironmentVariables["SteamAppId"]+
                        " requested="+requested+" active="+active);
                    if(Running()) throw new Exception("游戏已启动。");
                    var timer=Stopwatch.StartNew();
                    using(var child=Process.Start(plan)) {
                        int pid=child.Id;
                        Report("PROCESS_OK pid="+pid+" · "+(active==""?"全关":"等待 Lua 标记"));
                        var others=new HashSet<int>();
                        bool seen=false, complete=false;
                        do {
                            foreach(int id in Pids("slime"))
                                if (id!=pid && others.Add(id)) Report("OTHER_PID pid="+id);
                            if (!complete && active!="") {
                                try {
                                    var marks=Marks();
                                    if (!seen && marks.Any(m=>m.StartsWith("LUA_ENTRY "))) {
                                        seen=true; Report("LUA_ENTRY_SEEN · 同次入口已执行，模块结果见日志");
                                    }
                                    if (marks.Contains("LOAD_END") ||
                                        marks.Any(m=>m.StartsWith("ORIGINAL_FAILED") || m.StartsWith("COMMON_FAILED"))) {
                                        complete=true;
                                        Installed(marks);
                                    }
                                } catch(IOException) {}
                            }
                        } while(!child.WaitForExit(600));
                        timer.Stop();
                        int code=child.ExitCode;
                        Report("PROCESS_EXIT pid="+pid+" code="+code+" elapsed_ms="+timer.ElapsedMilliseconds);
                        if(command==null && active!="" && !seen && !Marks().Any(m=>m.StartsWith("LUA_ENTRY "))) {
                            for(int i=0;i<12;i++) {
                                foreach(int id in Pids("slime"))
                                    if (id!=pid && others.Add(id)) Report("OTHER_PID pid="+id);
                                Thread.Sleep(500);
                            }
                        }
                        return Finish(active,code,others.ToArray(),timer.ElapsedMilliseconds);
                    }
                } finally {if(held) gate.ReleaseMutex();}
            }
        }
        [STAThread]
        static int Main(string[] args) {
            var launch=new Launch();
            try {
                if(args.Length==0) {
                    Application.EnableVisualStyles();
                    Application.SetCompatibleTextRenderingDefault(false);
                    Application.Run(new Manager());
                    return 0;
                }
                var errors=new Dictionary<char,string>();
                if(args[0]=="check" && args.Length<=2) {
                    string choice=args.Length==2?args[1]:Storage.Load();
                    string active=Storage.Check(choice,errors);
                    var plan=Plan(choice,active,null);
                    foreach(var pair in errors) launch.Report("SKIP "+pair.Key+" "+pair.Value);
                    launch.Report("CHECK_ONLY requested="+choice+" active="+active+" errors="+errors.Count+
                        " context=manifest app="+plan.EnvironmentVariables["SteamAppId"]);
                    return errors.Count==0?0:1;
                }
                if(args[0]=="steam" && args.Length>=2) {
                    string requested=Storage.Load();
                    return launch.Start(requested,requested,args.Skip(1).ToArray());
                }
                throw new Exception("仅支持管理页、check [A] 或 steam %command%。");
            } catch(Exception e) {
                try {launch.Report("ERROR "+e.Message);} catch(Exception) {}
                if(args.Length==0 || args[0]=="steam") MessageBox.Show(e.Message,"Gumballs Loader");
                return 1;
            }
        }
    }
}
