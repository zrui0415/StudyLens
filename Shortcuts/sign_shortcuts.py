from pathlib import Path
import subprocess, shutil
p=Path(__file__).parent
out=p.parent/'build'
out.mkdir(exist_ok=True)
for stem in ('Pulse-Test', 'Study-Review-Tactile'):
    f=p/(stem+'.shortcut')
    shutil.copy2(f,out/(stem+'-unsigned.shortcut'))
    try:
        result=subprocess.run(['shortcuts','sign','--mode','anyone','--input',str(f),'--output',str(out/(stem+'.shortcut'))],timeout=45,check=False)
        print(stem, 'Apple signing succeeded' if result.returncode==0 else f'Apple signing unavailable: {result.returncode}')
    except (OSError,subprocess.TimeoutExpired) as ex:
        print(stem,'Apple signing unavailable:',type(ex).__name__)
shutil.copy2(p/'Black-Icon.png', out/'Black-Icon.png')
