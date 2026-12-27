using System;
using System.IO;
using System.Text;
using System.Text.RegularExpressions;
using System.Linq;
using System.Collections.Generic;
using System.Security.Cryptography;

namespace Workshop {
    static class Storage {
        internal static readonly string Root = Path.GetDirectoryName(typeof(Storage).Assembly.Location);
        internal static readonly string Game = Directory.GetParent(Root).FullName;
        internal static readonly string Exe = Path.Combine(Game,"slime.exe");
        internal static readonly string Config = Path.Combine(Root,"config","A");
        internal static readonly string Logs = Path.Combine(Root,"logs");
        internal static readonly string Choice = Path.Combine(Root,"selection.txt");
        internal static readonly Encoding Utf8 = new UTF8Encoding(false,true);
        internal const string IDs = "ABC";

        internal static void Validate(string ids) {
            if (ids!="" && ids!="A") throw new InvalidDataException("此版本仅支持模块 A。");
        }
        internal static string Load() {
            if (!File.Exists(Choice)) return "";
            var ids=File.ReadAllText(Choice,Utf8).Trim();
            // Ignore unavailable modules in a selection saved by a development build.
            if (!Regex.IsMatch(ids,@"\AA?B?C?\z")) throw new InvalidDataException("模块选择无效或重复，请重新保存。");
            return ids.Contains("A")?"A":"";
        }
        [System.Runtime.InteropServices.DllImport("kernel32.dll",CharSet=System.Runtime.InteropServices.CharSet.Unicode,SetLastError=true)]
        static extern bool MoveFileEx(string source,string target,int flags);
        // Same-directory rename. Replace only our selection; imports always use create-new semantics.
        static void Put(string file, byte[] bytes, bool replace) {
            Directory.CreateDirectory(Path.GetDirectoryName(file));
            string temp=file+"."+Guid.NewGuid().ToString("N")+".tmp";
            try {
                File.WriteAllBytes(temp,bytes);
                const int ReplaceExisting=1, WriteThrough=8;
                if (!MoveFileEx(temp,file,WriteThrough | (replace?ReplaceExisting:0)))
                    throw new System.ComponentModel.Win32Exception(System.Runtime.InteropServices.Marshal.GetLastWin32Error());
            } finally { if (File.Exists(temp)) File.Delete(temp); }
        }
        internal static void Save(string ids) {
            Validate(ids);
            Put(Choice,Utf8.GetBytes(ids+"\r\n"),true);
        }

        // Only the two text formats understood by A. Never run a file from import-copy.
        static byte[] ReadConfig(string file, bool title, out bool enabled) {
            if ((File.GetAttributes(file)&(FileAttributes.Directory|FileAttributes.ReparsePoint))!=0)
                throw new InvalidDataException("需要普通文本文件");
            byte[] bytes;
            using (var f=File.OpenRead(file)) {
                if (f.Length>65536 || f.Length==0) throw new InvalidDataException("空文件或超过 64 KiB");
                using(var r=new BinaryReader(f)) bytes=r.ReadBytes((int)f.Length);
            }
            string text=Utf8.GetString(bytes);
            if (text.StartsWith("\uFEFF",StringComparison.Ordinal)) text=text.Substring(1);
            if (text.Contains("\0")) throw new InvalidDataException("包含二进制数据");
            var keys=new HashSet<string>();
            int slots=0,number=0;
            enabled=true;
            foreach (string line in text.Split('\n')) {
                number++;
                string value=line.Split('#')[0].Trim(' ','\t','\r','\v','\f');
                if (value.Length==0) continue;
                var match=Regex.Match(value,@"\A(enabled|mode|[1-9])[ \t\r\v\f]*=[ \t\r\v\f]*(.*)\z");
                string key=match.Groups[1].Value, arg=match.Groups[2].Value;
                string err="第 "+number+" 行格式无效或重复";
                if (!match.Success || !keys.Add(key)) throw new InvalidDataException(err);
                if (key=="enabled") {
                    if (arg!="on" && arg!="off") throw new InvalidDataException(err);
                    enabled=arg=="on";
                } else if (key=="mode") {
                    if (arg!="partial" && arg!="complete") throw new InvalidDataException(err);
                } else {
                    slots++;
                    var ids=new HashSet<int>();
                    foreach (string token in arg.Split(',')) {
                        string id=token.Trim(' ','\t','\r','\v','\f');
                        int n;
                        if (!Regex.IsMatch(id,@"\A[1-9][0-9]*\z") || !Int32.TryParse(id,out n) || !ids.Add(n))
                            throw new InvalidDataException(err);
                    }
                }
            }
            if (title && !keys.Contains("enabled")) throw new InvalidDataException(Path.GetFileName(file)+" 缺少 enabled");
            if (enabled && slots==0) throw new InvalidDataException("启用时需要装备");
            return bytes;
        }
        internal static string ConfigSummary() {
            var result=new List<string>();
            foreach (string name in new[]{"loadout.txt","title.txt","shop.txt"}) {
                string path=Path.Combine(Config,name);
                if (!File.Exists(path) && File.Exists(path+".gas-old")) path+=".gas-old";
                bool on=false;
                if (File.Exists(path)) ReadConfig(path,name!="loadout.txt",out on);
                result.Add((name=="shop.txt"?"商店":name=="title.txt"?"称号":"下楼")+(on?"开":"关"));
            }
            return String.Join(" · ",result);
        }
        internal static string Import() {
            var result=new List<string>();
            foreach (string name in new[]{"loadout.txt","title.txt"}) {
                string source=Path.Combine(Root,"import-copy",name),target=Path.Combine(Config,name);
                string status;
                try {
                    if (File.Exists(target) || File.Exists(target+".gas-old")) status="已有配置或恢复备份，跳过";
                    else if (!File.Exists(source) && !Directory.Exists(source)) status="未提供副本";
                    else {
                        bool on;
                        byte[] bytes=ReadConfig(source,name=="title.txt",out on);
                        Put(target,bytes,false);
                        status="已导入 · "+(on?"自动换装开启":"关闭");
                    }
                } catch(Exception e) {status="失败 · "+e.Message;}
                result.Add(name+"  "+status);
            }
            return String.Join(Environment.NewLine,result);
        }

        static IEnumerable<string> Manifest(string resource) {
            using(var reader=new StreamReader(typeof(Storage).Assembly.GetManifestResourceStream(resource))) {
                string row;
                while ((row=reader.ReadLine())!=null) yield return row;
            }
        }
        static void Verify(string root,string row) {
            string file=row.Substring(66);
            using(var sha=SHA256.Create())
            using(var stream=File.OpenRead(Path.Combine(root,file))) {
                string digest=BitConverter.ToString(sha.ComputeHash(stream)).Replace("-","");
                if (!String.Equals(row.Substring(0,64),digest,StringComparison.OrdinalIgnoreCase))
                    throw new InvalidDataException("文件版本不符 · "+file);
            }
        }
        internal static string Check(string ids, Dictionary<char,string> errors) {
            Validate(ids);
            if (Path.GetFileName(Root)!="Gumballs_Loader" || !File.Exists(Exe))
                throw new InvalidDataException("请将 Gumballs_Loader 放在 slime.exe 旁。");
            if (ids=="") return "";
            string entry=Path.Combine(Root,"entry");
            string[] game=Manifest("Game").ToArray(), mods=Manifest("Modules").ToArray();
            if (game.Length!=86 || mods.Length!=11) throw new InvalidDataException("内置清单不完整");
            // Bootstrap failures stop the launch. Other mismatches disable A.
            for(int i=0;i<11;i++) Verify(Game,game[i]);
            try {
                for(int i=11;i<game.Length;i++) Verify(Game,game[i]);
            } catch(Exception e) {errors['A']=e.Message;}
            Verify(entry,mods[0]);
            var known=new HashSet<string>(mods.Select(r=>Path.GetFullPath(Path.Combine(entry,r.Substring(66)))),StringComparer.OrdinalIgnoreCase);
            foreach(string file in Directory.GetFiles(entry,"*.lua",SearchOption.AllDirectories))
                if (!known.Contains(file)) throw new InvalidDataException("发现额外 Lua 入口或文件 · "+file);
            foreach(char id in ids) {
                if(errors.ContainsKey(id)) continue;
                try {
                    foreach(string row in mods.Where(r=>r.Substring(66).StartsWith("gl05/"+id+"/",StringComparison.Ordinal)))
                        Verify(entry,row);
                    if (id=='A') ConfigSummary();
                } catch(Exception e) {errors[id]=e.Message;}
            }
            return new string(ids.Where(id=>!errors.ContainsKey(id)).ToArray());
        }
    }
}
