using System;
using System.Diagnostics;
using System.Globalization;
using System.IO;
using System.Text;
using System.Text.RegularExpressions;
using System.Threading;
using Windows.Media.Control;

// Read only. Transport buttons still use the existing qq-nowplaying.ps1 commands.
internal static class TreeDockMusic {
    static GlobalSystemMediaTransportControlsSessionManager manager;
    static readonly CultureInfo Invariant=CultureInfo.InvariantCulture;
    static readonly Regex Breaks=new Regex(@"[\r\n|#]");
    static readonly Regex Separator=new Regex(@"\s+-\s+");
    static string Clean(string value, string fallback) {
        string clean=Breaks.Replace(value ?? "", " ").Trim();
        return clean.Length==0?fallback:clean;
    }
    static T WaitFor<T>(Windows.Foundation.IAsyncOperation<T> op) where T : class {
        var clock=Stopwatch.StartNew();
        while(op.Status==Windows.Foundation.AsyncStatus.Started){
            if(clock.ElapsedMilliseconds>=1500){op.Cancel();return null;}
            Thread.Sleep(8);
        }
        try{return op.GetResults();}finally{op.Close();}
    }
    static GlobalSystemMediaTransportControlsSession FindQQ() {
        if(manager==null) {
            manager=WaitFor(GlobalSystemMediaTransportControlsSessionManager.RequestAsync());
        }
        if(manager!=null) foreach(var s in manager.GetSessions()) {
            if(s.SourceAppUserModelId.IndexOf("QQMusic",StringComparison.OrdinalIgnoreCase)>=0) return s;
        }
        return null;
    }
    static string FallbackCaption() {
        Process[] procs=Process.GetProcessesByName("QQMusic");
        try {foreach(var p in procs){
            try{string t=p.MainWindowTitle;if(!String.IsNullOrEmpty(t))return t;}catch(InvalidOperationException){}
        }} finally {foreach(var p in procs)p.Dispose();}
        return "";
    }
    static string Format(string name,string author,bool session,bool playing,double ratio,string caption) {
        string title=Clean(name,"QQ音乐"),artist=Clean(author,session?"QQ音乐":"未在播放");
        string window=Clean(caption,"");
        if(title=="QQ音乐" && window.Length>0 && !window.StartsWith("QQ音乐") && !window.StartsWith("桌面歌词")) {
            string[] a=Separator.Split(window,2);
            title=Clean(a[0],"QQ音乐");artist=a.Length>1?Clean(a[1],"QQ音乐"):"QQ音乐";
        }
        if(title=="QQ音乐" && playing)artist="正在播放";
        else if(session && !playing)artist="已暂停 · "+artist;
        return title+"\n"+artist+"\n"+(playing?"1":"0")+"\n"+Math.Max(0.0,Math.Min(1.0,ratio)).ToString("0.000",Invariant)+"\n";
    }
    static string Current() {
        bool playing=false,hasSession=false;string title=null,artist=null;double ratio=0;
        try {
            var session=FindQQ();
            if(session!=null) {
                hasSession=true;
                var props=WaitFor(session.TryGetMediaPropertiesAsync());
                if(props!=null){title=props.Title;artist=props.Artist;}
                playing=session.GetPlaybackInfo().PlaybackStatus==GlobalSystemMediaTransportControlsSessionPlaybackStatus.Playing;
                var timing=session.GetTimelineProperties();
                long span=timing.EndTime.Ticks-timing.StartTime.Ticks;
                if(span>0)ratio=(timing.Position.Ticks-timing.StartTime.Ticks)/(double)span;
            }
        }catch{manager=null;}
        return Format(title,artist,hasSession,playing,ratio,Clean(title,"QQ音乐")=="QQ音乐"?FallbackCaption():null);
    }
    static bool Check() {
        return Format("Live","Artist",true,true,0.25,"Old - Info")=="Live\nArtist\n1\n0.250\n" &&
          Format("Live","Artist",true,false,1.02,"")=="Live\n已暂停 · Artist\n0\n1.000\n" &&
          Format(null,null,false,false,0,"Name - Singer")=="Name\nSinger\n0\n0.000\n" &&
          Format(null,null,false,false,0,"")=="QQ音乐\n未在播放\n0\n0.000\n" &&
          Clean("Test\nSong#1|x","")=="Test Song 1 x";
    }
    [MTAThread]
    static int Main(string[] args) {
        if(args.Length>0) {
            if(args.Length!=1 || args[0]!="--self-test")return 2;
            try {if(!Check())return 3; FindQQ(); string t=Current();return manager!=null && t.Split('\n').Length==5 ? 0:4;}catch{return 5;}
        }
        using(var mutex=new Mutex(false,@"Local\TreeTasksQQNowPlaying")) {
            try{if(!mutex.WaitOne(0))return 0;}catch(AbandonedMutexException){}
            string file=Path.Combine(AppDomain.CurrentDomain.BaseDirectory,@"Rainmeter\Skins\TreeDock\@Resources\nowplaying.txt");
            if(!Directory.Exists(Path.GetDirectoryName(file)))return 6;
            string last=null;
            var utf=new UTF8Encoding(false);
            for(;;) {
                try {
                    string status=Current();
                    if(status!=last || !File.Exists(file)){
                        byte[] buf=utf.GetBytes(status);
                        using(var fs=new FileStream(file,FileMode.Create,FileAccess.Write,FileShare.ReadWrite)) fs.Write(buf,0,buf.Length);
                        last=status;
                    }
                }catch{manager=null;last=null;}
                Thread.Sleep(700);
            }
        }
    }
}
