# HaGRID gesture subset

Images come from Christian Mills's [384p HaGRID sample](https://huggingface.co/datasets/cj-mills/hagrid-sample-30k-384p/tree/40b00da827c57b98efb5bc73f5abf49307c713d4), derived from [HaGRID by Alexander Kapitanov and collaborators](https://github.com/hukenovs/hagrid). The sample and its local derivatives are licensed under [Creative Commons Attribution-ShareAlike 4.0 International](https://creativecommons.org/licenses/by-sa/4.0/).

The JPEG files retain the bytes from the 384p source archive. The classifier maps `fist` to rock, `palm` to paper, and `peace` to scissors. One fist-folder image had only a `no_gesture` annotation and was excluded. The annotations manifest preserves the original normalized top-left bounding boxes, source paths, and participant IDs. The labels directory converts matching boxes to normalized center coordinates with class IDs 0, 1, and 2.

Participants were sorted by ID, shuffled with seed 241, then assigned approximately 80%, 10%, and 10% to train, validation, and test. All images from a participant stay in one split. The separate Roboflow data keeps its source splits.

| Split | Participants | Rock | Paper | Scissors |
| --- | ---: | ---: | ---: | ---: |
| Train | 2,115 | 1,388 | 1,453 | 1,410 |
| Validation | 264 | 170 | 174 | 191 |
| Test | 265 | 176 | 143 | 168 |
