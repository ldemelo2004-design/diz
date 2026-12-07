// Crop coordinates are in crop-frame units (width 1); rotation in radians.
export function constrainCrop(width,height,aspect,transform){
 const angle=transform.angle||0,c=Math.cos(angle),s=Math.sin(angle),h=1/aspect;
 const min=Math.max((Math.abs(c)+Math.abs(s)*h)/width,(Math.abs(s)+Math.abs(c)*h)/height);
 const scale=min*Math.max(1,Math.min(5,transform.zoom||1));
 const bx=Math.max(0,(width*scale-Math.abs(c)-Math.abs(s)*h)/2),by=Math.max(0,(height*scale-Math.abs(s)-Math.abs(c)*h)/2);
 const x=transform.x||0,y=transform.y||0,ux=Math.max(-bx,Math.min(bx,c*x+s*y)),uy=Math.max(-by,Math.min(by,-s*x+c*y));
 return {...transform,x:c*ux-s*uy,y:s*ux+c*uy,scale,min,zoom:scale/min,angle};
}
export function zoomAt(width,height,aspect,t,zoom,x,y){
 const prev=constrainCrop(width,height,aspect,t),next=constrainCrop(width,height,aspect,{...prev,zoom}),ratio=next.scale/prev.scale;
 return constrainCrop(width,height,aspect,{...next,x:x+(prev.x-x)*ratio,y:y+(prev.y-y)*ratio});
}
export function paintCrop(ctx,image,aspect,t,width){
 const p=constrainCrop(image.naturalWidth,image.naturalHeight,aspect,t);
 ctx.save();ctx.translate(width*(.5+p.x),width*(.5/aspect+p.y));ctx.rotate(p.angle);ctx.scale(p.mirror?-p.scale*width:p.scale*width,p.scale*width);ctx.drawImage(image,-image.naturalWidth/2,-image.naturalHeight/2);ctx.restore();
}
