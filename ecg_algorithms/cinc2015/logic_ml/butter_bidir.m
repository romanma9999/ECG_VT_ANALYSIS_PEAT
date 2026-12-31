function [y,h,w] = butter_bidir(cF,x,Fs,fil_order,fil_type)

cf_norm = [];
F_nyquist = Fs/2;

if (length(cF) == 1)
    cf_norm = cF/F_nyquist;
else
    cf_norm(1) = cF(1)/F_nyquist;
    cf_norm(2) = cF(2)/F_nyquist;
end

cF_norm = [cf_norm];

[b,a] = butter(fil_order,cF_norm,fil_type);

x1 = filter(b,a,x);
x2 = fliplr(x1);
x3 = filter(b,a,x2);
y = fliplr(x3);

[h1,w1] = freqz(b,a,2000);

h = 20*log10(abs(h1));
w = w1/pi;
