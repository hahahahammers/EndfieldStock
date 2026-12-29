// 截图仅在内存中处理。坐标从每行的竖条轮廓和右端蓝、黄文字推算。
using System;
using System.Drawing;
using System.Drawing.Imaging;
using System.Drawing.Drawing2D;
using System.Collections.Generic;
using System.Runtime.InteropServices;
using System.Windows.Forms;
using System.IO;
using System.Threading;

public sealed class RowScan {
    [DllImport("user32.dll")] public static extern uint GetClipboardSequenceNumber();
    // 微信、QQ 和系统截图可能同时提供 PNG 和 DIB。优先取 PNG，后备采用标准位图。
    public static Bitmap ReadImage(){
        for(int tries=0;tries<6;tries++){
            try {
                if(Clipboard.ContainsData("PNG")){
                    var stream=Clipboard.GetData("PNG") as Stream;
                    if(stream!=null) {
                        try { stream.Position=0; using(var image=Image.FromStream(stream)) return new Bitmap(image); }
                        catch(ArgumentException){}
                    }
                }
                using(var image=Clipboard.GetImage()){if(image!=null) return new Bitmap(image);}
            } catch(ExternalException){} catch(ThreadStateException){}
            Thread.Sleep(55);
        }
        return null;
    }
    readonly int w,h;
    readonly byte[] rgb;
    int pos(int x,int y){return (y*w+x)*4;}
    // 竖线颜色取决于品质，灰色也有效。仅检查形状和相对背景的对比度。
    int Delta(int a,int b){
        return Math.Max(Math.Abs(rgb[a]-rgb[b]),
            Math.Max(Math.Abs(rgb[a+1]-rgb[b+1]),Math.Abs(rgb[a+2]-rgb[b+2])));
    }
    bool Divider(int x,int mid,int size){
        int pad=Math.Max(3,(int)Math.Round(size*0.135));
        if(x<pad || x+pad>=w)return false;
        // 在三个高度验证两侧都是同一行底色，排除图表边界和文字笔画。
        for(int j=-1;j<=1;j++){
            int p=pos(x,mid+j*size/4),left=p-4*pad,right=p+4*pad;
            if(Delta(left,right)>46 || Delta(p,left)<42 || Delta(p,right)<42)return false;
        }
        return true;
    }
    bool ink(int p,bool blue){
        int b=rgb[p],g=rgb[p+1],r=rgb[p+2];
        return blue ? b>135 && b>r+55 && g>r+25 && b>g-5 : r>128 && g>92 && g>b+48 && r>b+65 && r>=g-10;
    }
    RowScan(Bitmap src){
        w=src.Width;h=src.Height;
        rgb=new byte[w*h*4];
        using(var bmp=new Bitmap(w,h,PixelFormat.Format32bppArgb)){
            // 明确使用相同的源、目标像素范围，忽略剪贴板图片的 DPI 元数据。
            using(var g=Graphics.FromImage(bmp))
                g.DrawImage(src,new Rectangle(0,0,w,h),0,0,w,h,GraphicsUnit.Pixel);
            var data=bmp.LockBits(new Rectangle(0,0,w,h),ImageLockMode.ReadOnly,PixelFormat.Format32bppArgb);
            Marshal.Copy(data.Scan0,rgb,0,rgb.Length);
            bmp.UnlockBits(data);
        }
    }
    class Row { public int x,y; public double scale; }
    List<Row> Detect(){
        var rows=new List<Row>();
        for(int x=5;x<w-200;x++) {
            for(int y=0;y<h;){
                int top=y,basePixel=pos(x,y);
                // 同一条竖线上的颜色应近似不变，允许截图压缩与边缘抗锯齿。
                do{y++;}while(y<h && Delta(pos(x,y),basePixel)<32);
                int size=y-top,mid=(y+top)/2;
                if(size<14 || size>Math.Min(380,w/10) || mid<size*0.65 || h-mid<size*0.65) continue;
                if(x<size*1.8 || x+size*13>=w || !Divider(x,mid,size))continue;
                if(rows.Exists(r=>Math.Abs(r.y-mid)<size*0.8)) continue;
                // 真正的数值区同一列上下分别有生产和消耗，中间有空隙。
                int left=x+size*13,right=Math.Min(w-1,x+size*24);
                int matches=0,rx=0;
                for(int k=right;k>=left;k--){
                    int a=0,b=0;
                    for(int dy=size/11;dy<=size*0.64;dy++){
                        if(ink(pos(k,mid-dy),true))a++;
                        if(ink(pos(k,mid+dy),false))b++;
                    }
                    if(a>=Math.Max(1,size/26) && b>=Math.Max(1,size/26)){
                        if(rx==0)rx=k;
                        if(rx-k<size*2.9) matches++;
                    }
                }
                if(matches<size*0.43 || rx==0) continue;
                double s=(rx-x)/1016.0;
                if(mid-33*s<0 || mid+33*s>=h || x<86*s)continue;
                // 数值区和趋势图之间有留白，图表的蓝黄交界不能作为数值列。
                int gap=0;
                for(int k=rx-(int)(218*s);k<rx-(int)(179*s);k++){
                    if(ink(pos(k,mid-(int)(17*s)),true) || ink(pos(k,mid+(int)(17*s)),false))gap++;
                }
                if(gap>12*s)continue;
                rows.Add(new Row{x=x,y=mid,scale=s});
            }
        }
        rows.Sort((a,b)=>a.y.CompareTo(b.y));
        return rows;
    }
    // 把深色和浅色两种统计行统一转换为白底黑字，避免中间的曲线干扰识别。
    void Crop(Graphics g, Row row, int left,int top,int width,int height,int dx,int dy,int mode){
        int x0=Math.Max(0,row.x+(int)Math.Round(left*row.scale));
        int y0=Math.Max(0,row.y+(int)Math.Round(top*row.scale));
        int x1=Math.Min(w,row.x+(int)Math.Round((left+width)*row.scale));
        int y1=Math.Min(h,row.y+(int)Math.Round((top+height)*row.scale));
        if(x1<=x0 || y1<=y0)return;
        int lum=rgb[pos(Math.Max(0,row.x-(int)Math.Ceiling(5*row.scale)),row.y)+1];
        bool dark=lum<136;
        int cw=x1-x0,ch=y1-y0;
        using(var cell=new Bitmap(cw,ch,PixelFormat.Format32bppArgb)){
            for(int j=0;j<ch;j++)for(int i=0;i<cw;i++){
                int p=pos(x0+i,y0+j);
                int r=rgb[p+2],b=rgb[p],v=rgb[p+1];
                int c=mode==0 ? (dark ? (v-68)*2 : (209-v)*2) : (mode==1 ? Math.Min(b-r-28,b-75)*2 : Math.Min(r-b-28,r-77)*2);
                // 浅色底上的抗锯齿边缘颜色较淡，过度增强会把相邻数字粘成一个字。
                if(mode!=0 && !dark)c=((mode==1 ? b-r : r-b)-80)*2;
                if(mode==0 && Math.Max(r,Math.Max(v,b))-Math.Min(r,Math.Min(v,b))>75 && !(r>v+60 && r>b+60))c=0;
                if(mode==0 && r>v+60 && r>b+60)c=255;
                int a=255-Math.Max(0,Math.Min(255,c));
                cell.SetPixel(i,j,Color.FromArgb(a,a,a));
            }
            int dw=(int)Math.Round(cw*2/row.scale),dh=(int)Math.Round(ch*2/row.scale);
            g.DrawImage(cell,new Rectangle(dx+width*2-dw,dy+(2*height-dh)/2,dw,dh));
        }
    }
    // 交给第二个识别器前，沿斜杠左边的字间空隙去掉“/分钟”。
    // 保留原图供中文引擎识别名称、仓储和完整速率，两种结果可交叉核对。
    public static Bitmap Numbers(Bitmap source){
        var sheet=new Bitmap(source.Width,source.Height);
        using(var g=Graphics.FromImage(sheet)){
            g.DrawImage(source,new Rectangle(0,0,source.Width,source.Height),0,0,source.Width,source.Height,GraphicsUnit.Pixel);
            for(int top=0;top<sheet.Height;top+=100){
                int best=Int32.MaxValue,cut=962;
                for(int x=945;x<=975;x++){
                    int inkCount=0;
                    for(int y=top+8;y<top+92;y++)if(source.GetPixel(x,y).R<130)inkCount++;
                    int score=inkCount*8+Math.Abs(x-962);
                    if(score<best){cut=x;best=score;}
                }
                g.FillRectangle(Brushes.White,cut,top,source.Width-cut,100);
            }
        }
        return sheet;
    }
    // 每行规范成 1120×200，上排是名称与生产，下排是库存与消耗。
    public static Bitmap Sheet(Bitmap image){
        if(image==null || image.Width<310 || image.Height<28 || (long)image.Width*image.Height>36000000)return null;
        var scan=new RowScan(image);var rows=scan.Detect();
        if(rows.Count==0 || rows.Count>36)return null;
        var bmp=new Bitmap(1120,rows.Count*200);
        using(var g=Graphics.FromImage(bmp)){
            g.Clear(Color.White);
            g.InterpolationMode=InterpolationMode.HighQualityBicubic;
            for(int i=0;i<rows.Count;i++){
                var r=rows[i];
                scan.Crop(g,r,-312,-35,308,34,30,i*200+16,0);
                scan.Crop(g,r,-270,1,266,34,114,i*200+116,0);
                scan.Crop(g,r,835,-35,184,34,723,i*200+16,1);
                scan.Crop(g,r,835,1,184,34,723,i*200+116,2);
                // 从右对齐的名称向左扫描。遇到大块空白时，左侧是星标、行号等干扰。
                int line=i*200;
                int start=646;
                for(int x=640;x>=30;x--){
                    int count=0;
                    for(int y=line+18;y<line+82;y++)if(bmp.GetPixel(x,y).G<125)count++;
                    if(count>=3)start=x;
                    if(start<646 && start-x>=22)break;
                }
                // 必须先清空非名称区域，再放辅助文字，否则容易产生“0物资息壤”。
                // 支持两字名称：给 OCR 足够的连续文本，解析时去掉辅助文字。
                if(start<646)g.FillRectangle(Brushes.White,0,line,Math.Max(0,start-6),100);
                if(start>155 && start<646){
                    using(var font=new Font("Microsoft YaHei",46,FontStyle.Regular,GraphicsUnit.Pixel))
                        g.DrawString("物资",font,Brushes.Black,start-110,line+16);
                }
            }
        }
        return bmp;
    }
}
