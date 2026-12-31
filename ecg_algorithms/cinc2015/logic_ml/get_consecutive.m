function seqlen = get_consecutive(signal)

signal = diff(signal);
diffpts = diff(find(diff(signal)==0));
seqpts = find([diffpts inf]> 1);
seqlen = diff([0 seqpts]) + 1;
