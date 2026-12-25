# 3.18.48 that calls itself 3.18.31: another source with the same uname -r
cd $S; L=$S/q/linux-3.18.48; sed -i 's/^SUBLEVEL = .*/SUBLEVEL = 31/' $L/Makefile; bash bk.sh $L > b48.log 2>&1 && cp $L/arch/arm/boot/zImage zn-other && echo "other built"
