using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;
using System.Text.RegularExpressions;
using System.Threading;
using Microsoft.Win32.SafeHandles;

namespace SpiritNative
{
    // One instance belongs to the pet's GPU worker. No additional worker thread.
    public sealed class GpuSampler : IDisposable
    {
        private const uint MoreData = 0x800007D2;
        private const uint DoubleFormat = 0x00000200;
        private const uint MaxBuffer = 32 * 1024 * 1024;
        private const string CounterPath = @"\GPU Engine(*)\Utilization Percentage";
        private static readonly Regex Adapter = new Regex(@"luid_0x[0-9a-f]+_0x([0-9a-f]+)",
            RegexOptions.IgnoreCase | RegexOptions.CultureInvariant);

        // PDH_FMT_COUNTERVALUE and PDH_FMT_COUNTERVALUE_ITEM_W, using the double union arm.
        [StructLayout(LayoutKind.Sequential)]
        private struct Value { public uint Status; public double Number; }
        [StructLayout(LayoutKind.Sequential)]
        private struct Item { public IntPtr Name; public Value Data; }
        private static readonly int Stride = Marshal.SizeOf(typeof(Item));

        private sealed class QueryHandle : SafeHandleZeroOrMinusOneIsInvalid
        {
            public QueryHandle() : base(true) { }
            // Closing the query also releases all its counters.
            protected override bool ReleaseHandle() { return PdhCloseQuery(handle) == 0; }
        }

        [DllImport("pdh.dll", ExactSpelling = true, CharSet = CharSet.Unicode)]
        [DefaultDllImportSearchPaths(DllImportSearchPath.System32)]
        private static extern uint PdhOpenQueryW(string log, UIntPtr data, out QueryHandle query);
        [DllImport("pdh.dll", ExactSpelling = true, CharSet = CharSet.Unicode)]
        [DefaultDllImportSearchPaths(DllImportSearchPath.System32)]
        private static extern uint PdhAddEnglishCounterW(QueryHandle query, string path,
            UIntPtr data, out IntPtr counter);
        [DllImport("pdh.dll", ExactSpelling = true)]
        [DefaultDllImportSearchPaths(DllImportSearchPath.System32)]
        private static extern uint PdhCollectQueryData(QueryHandle query);
        [DllImport("pdh.dll", ExactSpelling = true)]
        [DefaultDllImportSearchPaths(DllImportSearchPath.System32)]
        private static extern uint PdhGetFormattedCounterArrayW(IntPtr counter, uint format,
            ref uint size, out uint count, IntPtr buffer);
        [DllImport("pdh.dll", ExactSpelling = true)]
        [DefaultDllImportSearchPaths(DllImportSearchPath.System32)]
        private static extern uint PdhCloseQuery(IntPtr query);

        private readonly QueryHandle query;
        private readonly IntPtr counter;
        private readonly object gate = new object();
        private byte[] buffer;
        public uint LastItemCount { get; private set; }
        public int LastUsableCount { get; private set; }

        private static void Check(string operation, uint code)
        {
            if (code != 0)
                throw new InvalidOperationException(operation + " failed, PDH 0x" + code.ToString("X8"));
        }

        public GpuSampler()
        {
            Check("Open", PdhOpenQueryW(null, UIntPtr.Zero, out query));
            try
            {
                Check("Add", PdhAddEnglishCounterW(query, CounterPath, UIntPtr.Zero, out counter));
                if (counter == IntPtr.Zero) throw new InvalidOperationException("GPU counter unavailable.");
            }
            catch { query.Dispose(); throw; }
        }

        public double Read()
        {
            lock (gate)
            {
                if (query.IsClosed) throw new ObjectDisposedException("GpuSampler");
                LastItemCount = 0;
                LastUsableCount = 0;
                // Keep each sample window at one second, independent of the external polling delay.
                Check("Collect first sample", PdhCollectQueryData(query));
                Thread.Sleep(1000);
                Check("Collect second sample", PdhCollectQueryData(query));
                try { return ReadArray(); }
                finally { GC.KeepAlive(query); }
            }
        }

        private double ReadArray()
        {
            for (int attempt = 0; attempt < 3; attempt++)
            {
                uint count, size = 0;
                // Requery the required size after a short buffer. The old size is unreliable.
                if (buffer == null || attempt != 0)
                {
                    uint rc = PdhGetFormattedCounterArrayW(counter, DoubleFormat, ref size, out count, IntPtr.Zero);
                    if (rc != MoreData) Check("Size", rc);
                    if (size < Stride || size > MaxBuffer) throw new InvalidOperationException("Invalid GPU buffer size.");
                    buffer = new byte[Math.Min(MaxBuffer, size + 8192u)];
                }
                size = (uint)buffer.Length;
                GCHandle pinned = GCHandle.Alloc(buffer, GCHandleType.Pinned);
                try
                {
                    IntPtr address = pinned.AddrOfPinnedObject();
                    uint rc = PdhGetFormattedCounterArrayW(counter, DoubleFormat, ref size, out count, address);
                    if (rc == MoreData) continue;
                    Check("Format", rc);
                    if (count == 0 || size > buffer.Length || count > size / Stride)
                        throw new InvalidOperationException("Invalid GPU data size.");
                    LastItemCount = count;
                    return Aggregate(address, checked((int)size), checked((int)count));
                }
                finally { pinned.Free(); }
            }
            throw new InvalidOperationException("GPU instance list unstable.");
        }

        private double Aggregate(IntPtr address, int size, int count)
        {
            var sums = new Dictionary<string, double>(StringComparer.OrdinalIgnoreCase);
            for (int i = 0; i < count; ++i)
            {
                Item item = (Item)Marshal.PtrToStructure(IntPtr.Add(address, i * Stride), typeof(Item));
                // Only PDH_CSTATUS_VALID_DATA and PDH_CSTATUS_NEW_DATA are valid readings.
                double value = item.Data.Number;
                if (item.Data.Status > 1 || Double.IsNaN(value) || Double.IsInfinity(value)) continue;
                long offset = item.Name.ToInt64() - address.ToInt64();
                if (offset < count * Stride || offset > size - 2 || (offset & 1L) != 0)
                    throw new InvalidOperationException("Invalid GPU instance name.");
                int start = (int)offset, end = start;
                while (end <= size - 2 && (buffer[end] != 0 || buffer[end + 1] != 0)) end += 2;
                if (end > size - 2) throw new InvalidOperationException("Unterminated GPU instance name.");
                string name = Marshal.PtrToStringUni(item.Name, (end - start) / 2);
                bool threeD = name.IndexOf("engtype_3d", StringComparison.OrdinalIgnoreCase) >= 0;
                if (!threeD && name.IndexOf("engtype_compute", StringComparison.OrdinalIgnoreCase) < 0 &&
                    name.IndexOf("engtype_VideoProcessing", StringComparison.OrdinalIgnoreCase) < 0 &&
                    name.IndexOf("engtype_videodecode", StringComparison.OrdinalIgnoreCase) < 0) continue;
                LastUsableCount++;
                if (value == 0) continue;
                Match match = Adapter.Match(name);
                string key = (match.Success ? match.Groups[1].Value : "gpu") + (threeD ? "|3d" : "|media");
                double previous;
                sums.TryGetValue(key, out previous);
                sums[key] = previous + value;
            }
            if (LastUsableCount == 0) throw new InvalidOperationException("No valid GPU engine readings.");
            double best3D = 0, bestAll = 0;
            foreach (var pair in sums)
            {
                double value = Math.Min(100, Math.Max(0, pair.Value));
                if (pair.Key.EndsWith("|3d", StringComparison.Ordinal)) best3D = Math.Max(best3D, value);
                bestAll = Math.Max(bestAll, value);
            }
            return Math.Round(best3D < 1 ? bestAll : best3D, 0);
        }

        public void Dispose()
        {
            lock (gate)
            {
                query.Dispose();
                buffer = null;
            }
        }
    }
}
