using System;
using System.IO;
using System.Linq;
using System.Drawing;
using System.Threading.Tasks;
using System.Collections.Generic;
using System.Windows.Forms;

namespace Workshop {
    internal sealed class Manager : Form {
        static readonly Color Ink=Color.FromArgb(30,49,61), Teal=Color.FromArgb(0,108,96),
            Muted=Color.FromArgb(78,97,108), Red=Color.FromArgb(164,55,31);
        readonly CheckBox[] toggles=new CheckBox[3];
        readonly Label[] status=new Label[3];
        readonly Label message;
        readonly TextBox history;
        readonly List<Button> buttons=new List<Button>();
        bool busy;
        string saved;
        string Selected {get{return new string(Storage.IDs.Where((id,i)=>toggles[i].Checked).ToArray());}}
        Label Caption(Control parent,string text,int x,int y,int w,int h,Color color,float size,bool bold=false) {
            var l=new Label {Text=text,ForeColor=color,Bounds=new Rectangle(x,y,w,h),AutoEllipsis=true,
                Font=new Font("Microsoft YaHei UI",size,bold?FontStyle.Bold:FontStyle.Regular),
                TextAlign=ContentAlignment.MiddleLeft,UseMnemonic=false};
            parent.Controls.Add(l);
            return l;
        }
        void AddButton(string title,int x,int width,Action click,bool primary=false) {
            var b=new Button {Text=title,Bounds=new Rectangle(x,485,width,42),Cursor=Cursors.Hand,
                FlatStyle=FlatStyle.Flat,BackColor=primary?Teal:Color.White,ForeColor=primary?Color.White:Ink};
            b.FlatAppearance.BorderColor=primary?Teal:Color.FromArgb(197,211,216);
            b.Click+=delegate {Try(click);};
            Controls.Add(b);
            buttons.Add(b);
        }
        internal Manager() {
            Text="不思议迷宫  ·  Mod 管理";
            Font=new Font("Microsoft YaHei UI",10);
            AutoScaleMode=AutoScaleMode.Dpi;
            AutoScaleDimensions=new SizeF(96,96);
            BackColor=Color.FromArgb(242,246,247);
            ClientSize=new Size(804,550);
            FormBorderStyle=FormBorderStyle.FixedSingle;
            MaximizeBox=false;
            StartPosition=FormStartPosition.CenterScreen;
            var header=new Panel {Bounds=new Rectangle(0,0,804,80),BackColor=Ink};
            Controls.Add(header);
            Caption(header,"不思议迷宫   /   Mod 管理",24,10,530,35,Color.White,16,true);
            Caption(header,"保存后下次启动生效。请先登录 Steam，直启期间不要再点库里的开始。",26,44,610,28,Color.FromArgb(199,221,223),9);
            Caption(header,"v0.7.0  ·  25202915",609,21,190,35,Color.FromArgb(129,226,207),10,true);
            string[] names={"Equipment Swapper","Dungeon Touch","灵魂链接"};
            string[] versions={"0.7.0","",""};
            string[] notes={"自动换装 Mod · 买东西、下楼、升称号时帮你换装备","开发中","预留位置"};
            for(int i=0;i<3;i++) {
                var row=new Panel {Bounds=new Rectangle(24,96+i*76,756,69),BackColor=Color.White};
                Controls.Add(row);
                var box=new CheckBox {Text=Storage.IDs[i]+"   "+names[i],Bounds=new Rectangle(16,6,249,30),
                    ForeColor=Ink,Font=new Font(Font,FontStyle.Bold)};
                box.Enabled=i==0;
                toggles[i]=box;
                row.Controls.Add(box);
                Caption(row,versions[i],270,6,110,30,Muted,9);
                Caption(row,notes[i],34,34,345,25,Muted,9);
                status[i]=Caption(row,"",386,4,358,61,Teal,9);
            }
            message=Caption(this,"",24,320,756,39,Ink,10,true);
            history=new TextBox {Bounds=new Rectangle(24,363,756,106),Multiline=true,ReadOnly=true,
                ScrollBars=ScrollBars.Vertical,BackColor=Color.White,ForeColor=Ink,BorderStyle=BorderStyle.FixedSingle,
                Font=new Font("Microsoft YaHei UI",9)};
            Controls.Add(history);
            AddButton("导入配置副本",24,149,Import);
            AddButton("仅检查",337,105,delegate {Inspect();});
            AddButton("保存选择",452,113,Save);
            AddButton("保存并直启游戏",575,205,Start,true);
            Try(delegate {
                saved=Storage.Load();
                for(int i=0;i<3;i++) toggles[i].Checked=saved.Contains(Storage.IDs[i]);
                Inspect();
            });
            foreach(var box in toggles) box.CheckedChanged+=delegate {
                ResetStatus();
                Say(Selected==saved?"与已保存选择一致，启动前会复查。":"选择尚未保存。仅检查不会写入或启动游戏。");
            };
            FormClosing+=delegate(object s,FormClosingEventArgs e) {
                if (busy && e.CloseReason==CloseReason.UserClosing) {
                    e.Cancel=true; Say("请保留管理页至游戏退出，以便记录退出码。可最小化窗口。");
                } else if (Selected!=saved && e.CloseReason==CloseReason.UserClosing)
                    e.Cancel=MessageBox.Show("放弃未保存的选择？",Text,MessageBoxButtons.YesNo)!=DialogResult.Yes;
            };
        }
        void Try(Action act) {
            try {act();} catch(Exception e) {Say(e.Message,true);}
        }
        void Say(string msg,bool error=false) {
            message.Text=msg;
            message.ForeColor=error?Red:Ink;
            history.AppendText(DateTime.Now.ToString("HH:mm:ss")+"   "+msg+Environment.NewLine);
        }
        void SetStatus(int i,string msg,bool error=false) {
            status[i].Text=msg; status[i].ForeColor=error?Red:toggles[i].Checked?Teal:Muted;
        }
        void ResetStatus() {
            for(int i=0;i<3;i++) SetStatus(i,i!=0?"暂未开放":toggles[i].Checked?"已勾选 · 待检查":"未启用");
        }
        string Inspect() {
            ResetStatus();
            var errors=new Dictionary<char,string>();
            string active=Storage.Check(Selected,errors);
            Launch.Plan(Selected,active,null);
            for(int i=0;i<3;i++) {
                char id=Storage.IDs[i];
                if (errors.ContainsKey(id)) {
                    SetStatus(i,errors[id],true); Say(id+" · "+errors[id],true);
                } else if(active.Contains(id)) SetStatus(i,"检查通过"+(i==0?" · "+Storage.ConfigSummary():""));
            }
            Say(Selected==""?"已核对 Steam 应用 "+Launch.AppId+" · 全关，直启不挂载 Mod。":errors.Count==0?
                "检查通过 · "+active+"   /   Steam 应用 "+Launch.AppId+" · 尚未启动":"检查未通过 · 详见各项原因。",errors.Count>0);
            return active;
        }
        void Save() {
            Storage.Save(Selected); saved=Selected;
            Say("已保存 · "+(saved==""?"全关":saved)+"，下次启动生效。");
        }
        void ShowModules(string active,string[] marks,bool exited) {
            foreach(char id in active) {
                string fail=Launch.Failure(marks,id);
                bool installed=marks.Count(s=>s==id+" INSTALLED")==1;
                SetStatus(Storage.IDs.IndexOf(id),fail??(installed?
                    (exited?"已确认安装 · 本次已退出":"已确认安装 · 运行中"):"未确认本次安装"),fail!=null || !installed);
                if (!exited && fail!=null) Say(fail,true);
            }
            string common=marks.FirstOrDefault(s=>s.StartsWith("ORIGINAL_FAILED") || s.StartsWith("COMMON_FAILED"));
            if (!exited && common!=null) Say(common,true);
        }
        void Import() {
            if (Launch.Running()) throw new Exception("请先退出游戏再导入。");
            if (MessageBox.Show("将旧配置的副本放在 Gumballs_Loader\\import-copy 内。\n只导入 loadout.txt 和 title.txt，已有目标跳过。\n保留副本里的自动换装开关，启用 A 时生效。继续吗？",
                Text,MessageBoxButtons.OKCancel,MessageBoxIcon.Information)!=DialogResult.OK) return;
            string result=Storage.Import();
            Inspect(); Say(result,result.Contains("失败"));
        }
        async void Start() {
            try {
                if (Launch.Running()) throw new Exception("游戏已在运行，请先退出。");
                if (!Launch.SteamRunning())
                    throw new Exception("请先启动并登录 Steam，再直启游戏。");
                string active=Inspect(), requested=Selected;
                if (active!=requested && (active=="" || MessageBox.Show("本次跳过检查失败的模块，只启动 "+active+"？\n保存时仍保留全部勾选项。",
                    Text,MessageBoxButtons.YesNo,MessageBoxIcon.Warning)!=DialogResult.Yes)) return;
                if (active.Contains("A") && Storage.ConfigSummary().Contains("开") &&
                    MessageBox.Show("当前配置有自动换装开启。"+Storage.ConfigSummary()+"。继续？",Text,
                    MessageBoxButtons.YesNo,MessageBoxIcon.Warning)!=DialogResult.Yes) return;
                Save();
                busy=true;
                foreach(Control c in buttons.Cast<Control>().Concat(toggles)) c.Enabled=false;
                var launch=new Launch();
                Say("运行记录   logs\\"+launch.Run+".log");
                launch.Notify=msg=>Invoke((Action)(()=>Say(msg)));
                launch.Installed=marks=>Invoke((Action)(()=>ShowModules(active,marks,false)));
                int result=await Task.Run(()=> {
                    try {return launch.Start(requested,active,null);}
                    catch(Exception e) {launch.Report("ERROR "+e.Message); throw;}
                });
                ShowModules(active,launch.Marks(),true);
                bool confirmed=launch.Summary.StartsWith("LUA_OK") || launch.Summary.StartsWith("VANILLA");
                if(!confirmed || (result!=0 && result!=1)) message.ForeColor=Red;
            } catch(Exception e) {Say(e.Message,true);}
            finally {
                busy=false;
                foreach(var button in buttons) button.Enabled=true;
                toggles[0].Enabled=true;
            }
        }
    }
}
