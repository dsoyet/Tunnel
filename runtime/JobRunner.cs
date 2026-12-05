// OpenAI Tunnel installer runtime; MPL-2.0. No service or desktop UI.
using System;
using System.IO;
using System.Runtime.InteropServices;
using System.Text;
using System.Threading;
using System.Diagnostics;
using Microsoft.Win32.SafeHandles;

public static class TunnelJob {
    [StructLayout(LayoutKind.Sequential)] struct SA { public int size; public IntPtr descriptor; public int inherit; }
    [StructLayout(LayoutKind.Sequential, CharSet=CharSet.Unicode)] struct SI {
        public int cb; public string reserved, desktop, title;
        public int x,y,xs,ys,xc,yc,fill,flags; public short show,cb2; public IntPtr reserved2,input,output,error;
    }
    [StructLayout(LayoutKind.Sequential)] struct PI { public IntPtr process,thread; public int pid,tid; }
    [StructLayout(LayoutKind.Sequential)] struct BASIC {
        public long processTime,jobTime; public uint flags; public UIntPtr min,max;
        public uint active; public UIntPtr affinity; public uint priority,scheduling;
    }
    [StructLayout(LayoutKind.Sequential)] struct IO { public ulong a,b,c,d,e,f; }
    [StructLayout(LayoutKind.Sequential)] struct LIMIT { public BASIC basic; public IO io; public UIntPtr a,b,c,d; }
    [DllImport("kernel32.dll",CharSet=CharSet.Unicode)] static extern IntPtr CreateJobObject(IntPtr a,string n);
    [DllImport("kernel32.dll",SetLastError=true)] static extern bool SetInformationJobObject(IntPtr j,int c,ref LIMIT l,int s);
    [DllImport("kernel32.dll",SetLastError=true)] static extern bool AssignProcessToJobObject(IntPtr j,IntPtr p);
    [DllImport("kernel32.dll",CharSet=CharSet.Unicode,SetLastError=true)] static extern bool CreateProcess(string app,StringBuilder args,IntPtr pa,IntPtr ta,bool inherit,uint flags,IntPtr env,string cwd,ref SI si,out PI pi);
    [DllImport("kernel32.dll")] static extern uint ResumeThread(IntPtr t);
    [DllImport("kernel32.dll")] static extern uint WaitForSingleObject(IntPtr h,uint ms);
    [DllImport("kernel32.dll")] static extern bool GetExitCodeProcess(IntPtr p,out uint code);
    [DllImport("kernel32.dll")] static extern bool TerminateProcess(IntPtr p,uint code);
    [DllImport("kernel32.dll")] static extern bool CloseHandle(IntPtr h);
    [DllImport("kernel32.dll",SetLastError=true)] static extern bool CreatePipe(out IntPtr r,out IntPtr w,ref SA sa,int size);
    [DllImport("kernel32.dll")] static extern bool SetHandleInformation(IntPtr h,uint mask,uint flags);
    static string Quote(string s) { return "\""+s.Replace("\"","\\\"")+"\""; }
    public static string Diagnose(string exe,string profile) {
        using(var p=new Process()) {
            p.StartInfo=new ProcessStartInfo(exe,"doctor --json --profile-file "+Quote(profile));
            p.StartInfo.UseShellExecute=false; p.StartInfo.CreateNoWindow=true;
            p.StartInfo.RedirectStandardOutput=true; p.StartInfo.RedirectStandardError=true;
            p.StartInfo.WorkingDirectory=Path.GetDirectoryName(profile);
            p.Start();
            var output=p.StandardOutput.ReadToEndAsync();
            var errors=p.StandardError.ReadToEndAsync();
            if(!p.WaitForExit(30000)) { p.Kill(); throw new TimeoutException("Profile diagnostic timed out."); }
            return output.Result; // diagnostics stay in memory and are never logged
        }
    }
    public static int Run(string exe,string profile,string log,EventWaitHandle stop) {
        IntPtr job=IntPtr.Zero,read=IntPtr.Zero,write=IntPtr.Zero;
        PI pi=new PI(); Thread pump=null;
        try {
            job=CreateJobObject(IntPtr.Zero,null);
            LIMIT limits=new LIMIT(); limits.basic.flags=0x2000; // KILL_ON_JOB_CLOSE
            if(job==IntPtr.Zero || !SetInformationJobObject(job,9,ref limits,Marshal.SizeOf(limits))) throw new System.ComponentModel.Win32Exception();
            SA sa=new SA(); sa.size=Marshal.SizeOf(sa); sa.inherit=1;
            if(!CreatePipe(out read,out write,ref sa,0)) throw new System.ComponentModel.Win32Exception();
            SetHandleInformation(read,1,0);
            SI si=new SI(); si.cb=Marshal.SizeOf(si); si.flags=0x100; si.output=write; si.error=write;
            // Suspend before assigning the job: no MCP child can escape the job during startup.
            string args=Quote(exe)+" run --profile-file "+Quote(profile)+" --log.file= --log.http-raw-unsafe=false";
            if(!CreateProcess(exe,new StringBuilder(args),IntPtr.Zero,IntPtr.Zero,true,0x08000004,IntPtr.Zero,Path.GetDirectoryName(profile),ref si,out pi)) throw new System.ComponentModel.Win32Exception();
            if(!AssignProcessToJobObject(job,pi.process)) { TerminateProcess(pi.process,1); throw new System.ComponentModel.Win32Exception(); }
            CloseHandle(write); write=IntPtr.Zero;
            IntPtr ownedRead=read; read=IntPtr.Zero;
            pump=new Thread(delegate() {
                try {
                    using(var stream=new FileStream(new SafeFileHandle(ownedRead,true),FileAccess.Read)) {
                        byte[] buffer=new byte[8192]; int count;
                        while((count=stream.Read(buffer,0,buffer.Length))>0) {
                            try {
                            if(File.Exists(log) && new FileInfo(log).Length+count>5*1024*1024) {
                                for(int i=3;i>=1;i--) { string target=log+"."+i; if(File.Exists(target)) File.Delete(target); string source=i==1?log:log+"."+(i-1); if(File.Exists(source)) File.Move(source,target); }
                            }
                            using(var output=new FileStream(log,FileMode.Append,FileAccess.Write,FileShare.ReadWrite)) output.Write(buffer,0,count);
                            } catch(IOException) { /* keep draining stdout even when disk is full */ }
                              catch(UnauthorizedAccessException) { /* keep the child responsive */ }
                        }
                    }
                } catch { /* logging failure must not expose data on the desktop */ }
            }); pump.IsBackground=true; pump.Start();
            ResumeThread(pi.thread);
            while(WaitForSingleObject(pi.process,250)==258) if(stop.WaitOne(0)) return 0;
            uint code; GetExitCodeProcess(pi.process,out code); return (int)code;
        } finally {
            if(job!=IntPtr.Zero) CloseHandle(job); // terminates entire managed process tree
            if(write!=IntPtr.Zero) CloseHandle(write);
            if(read!=IntPtr.Zero) CloseHandle(read);
            if(pi.thread!=IntPtr.Zero) CloseHandle(pi.thread);
            if(pi.process!=IntPtr.Zero) CloseHandle(pi.process);
            if(pump!=null) pump.Join(3000);
        }
    }
}
