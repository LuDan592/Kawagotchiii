local C={}
function C.prepare(path)
    assert(os.execute("mkdir -p '"..path:gsub("'","'\\''").."'"))
end
-- 每一步经真实主循环 update，等真实 draw 完成后验证和截图。
function C.sequence(ctx,steps)
    local s={n=0,i=0}
    function s:before()
        self.n=self.n+1
        if self.n%8==1 then
            self.i=self.i+1
            local step=steps[self.i]
            if not step then ctx.finish(0); return end
            if step.act then step.act() end
        end
    end
    function s:after_draw()
        if self.n%8~=0 then return end
        local step=steps[self.i]
        if step.verify then step.verify() end
        if step.shot then ctx.shot(step.shot) end
    end
    return s
end
return C
