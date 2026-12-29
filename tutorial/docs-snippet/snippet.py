import os
from roboflow import Roboflow
rf = Roboflow(api_key=os.environ["ROBOFLOW_API_KEY"])
model = rf.workspace().project("pcb-defect-detection-kfj7u").version(3).models()[0]
model.download()  # Downloads 'weights.pt' to your local folder
