cd $S; bash bk.sh $S/q/linux-3.18.31 > base.log 2>&1 && cp q/linux-3.18.31/arch/arm/boot/zImage z0 && cp q/linux-3.18.31/arch/arm/boot/Image i0 && echo base built && bash vall2.sh; echo done
