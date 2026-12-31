-- include.lua - Inserta el contenido de un fichero del repositorio en un
-- bloque de código:   ```{.python include="2_Practica/2_Parte/codigo/despliegue.py"}
--                      ```
-- Las rutas son relativas a la raíz del repositorio (build_pdf.sh ejecuta
-- pandoc desde allí), así la memoria muestra siempre el código entregado.
--
-- Extractos: con desde="patrón" sólo se inserta desde la primera línea que
-- cumple el patrón hasta la línea anterior a la que cumple antes="patrón" (o
-- hasta la que cumple hasta="patrón", incluida; sin ninguno, hasta el final).
-- Los patrones son de Lua:  ```{include="x.sh" desde="^f%(%)" antes="^g%(%)"}
function CodeBlock(el)
  local ruta = el.attributes.include
  if ruta == nil then
    return nil
  end
  local f = io.open(ruta, "r")
  if f == nil then
    io.stderr:write("include.lua: no se encuentra " .. ruta .. "\n")
    os.exit(1)
  end
  local texto = f:read("a")
  f:close()
  local desde, antes, hasta = el.attributes.desde, el.attributes.antes, el.attributes.hasta
  if desde == nil then
    el.text = texto:gsub("\n$", "")
  else
    local lineas, dentro = {}, false
    for linea in (texto .. "\n"):gmatch("(.-)\n") do
      if not dentro and linea:find(desde) then
        dentro = true
      end
      if dentro then
        if antes ~= nil and #lineas > 0 and linea:find(antes) then
          break
        end
        table.insert(lineas, linea)
        if hasta ~= nil and #lineas > 1 and linea:find(hasta) then
          break
        end
      end
    end
    if #lineas == 0 then
      io.stderr:write("include.lua: " .. ruta .. " no tiene ninguna línea con " .. desde .. "\n")
      os.exit(1)
    end
    -- quita la sangría común (extractos de dentro de un ConfigMap)
    local sangria
    for _, l in ipairs(lineas) do
      if l:find("%S") then
        local n = #l:match("^ *")
        if sangria == nil or n < sangria then sangria = n end
      end
    end
    for k, l in ipairs(lineas) do
      lineas[k] = l:sub((sangria or 0) + 1)
    end
    el.text = table.concat(lineas, "\n"):gsub("%s+$", "")
  end
  el.attributes.include = nil
  el.attributes.desde, el.attributes.antes, el.attributes.hasta = nil, nil, nil
  if el.attributes.titulo == nil then          -- título del cuadro (memoria_docx.py)
    el.attributes.titulo = ruta:match("[^/]+$") .. (desde ~= nil and " (extracto)" or "")
  end
  table.insert(el.classes, "listado")   -- estilo de listado largo (estilo.css)
  return el
end
