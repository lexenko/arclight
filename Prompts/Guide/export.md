# Export
export {"scenes":["id"],"format":"mp4"|"hevc"|"prores","scale":1}
  mp4: H.264, opaque. hevc: smaller files. prores: ProRes 4444 .mov with transparency for overlaying in an NLE.
  Files go to <project>/exports/<scene>.<ext> unless out_dir is given.
render_frames {"scene":"id","times":[0,1,2.5],"scale":0.25} returns one labelled contact-sheet image.
Use shots:[{scene,times}] for up to 6 scenes and 12 frames. Inspect a scene at 1:1 with time and focus (node id)
or region:[x,y,w,h] in canvas pixels. Inline images are bounded to 1280 px. Save a sheet for full detail.
style_set stores pipeline and asset_strategy. image_generate applies promptPrefix and avoid unless use_style:false.
Reference files must be project assets. upload_references:true requests separate permission before uploading.
For text use maxWidth, valign and styled runs. Draw a cubic shape with shape:"bezier", c1, c2, to and trim.
A group camera uses zoom, center and x/y pan. Set child parallax for depth. step:2 holds poses on twos.
Try key (ink/luma), duotone, grain or boil. Use post.motionBlur {samples:4,shutter:0.5,overlay:true} for 2D.
