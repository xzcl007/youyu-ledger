import { textRecognition } from '@kit.CoreVisionKit';
import { fileIo, picker } from '@kit.CoreFileKit';
import { image } from '@kit.ImageKit';
import { BusinessError } from '@kit.BasicServicesKit';

export interface OcrOutcome {
  text: string;
  confidence: number;
  message: string;
}

export class OcrService {
  async recognizeFromGallery(): Promise<OcrOutcome> {
    try {
      const photoPicker: picker.PhotoViewPicker = new picker.PhotoViewPicker();
      const result = await photoPicker.select({
        MIMEType: picker.PhotoViewMIMETypes.IMAGE_TYPE,
        maxSelectNumber: 1
      });
      if (result.photoUris.length === 0) {
        return { text: '', confidence: 0, message: '未选择图片' };
      }
      const uri: string = result.photoUris[0];
      const file: fileIo.File = fileIo.openSync(uri, fileIo.OpenMode.READ_ONLY);
      let pixelMap: image.PixelMap;
      try {
        const source: image.ImageSource = image.createImageSource(file.fd);
        pixelMap = await source.createPixelMap();
      } finally {
        fileIo.closeSync(file);
      }
      return await this.recognizePixelMap(pixelMap);
    } catch (error) {
      const e: BusinessError = error as BusinessError;
      return { text: '', confidence: 0, message: `读取图片失败: ${e.code} ${e.message}` };
    }
  }

  async recognizePixelMap(pixelMap: image.PixelMap): Promise<OcrOutcome> {
    try {
      const initOk: boolean = await textRecognition.init();
      if (!initOk) {
        return { text: '', confidence: 0, message: '文字识别服务初始化失败' };
      }
      const visionInfo: textRecognition.VisionInfo = { pixelMap: pixelMap };
      const result: textRecognition.TextRecognitionResult = await textRecognition.recognizeText(visionInfo);
      const texts: string[] = [];
      const blocks: textRecognition.TextBlock[] = result.blocks;
      for (let i: number = 0; i < blocks.length; i++) {
        const lines: textRecognition.TextLine[] = blocks[i].lines;
        for (let j: number = 0; j < lines.length; j++) {
          const lineValue: string = lines[j].value;
          if (lineValue.length > 0) {
            texts.push(lineValue);
          }
        }
      }
      const text: string = texts.length > 0 ? texts.join('\n') : result.value;
      const confidence: number = text.length > 0 ? 1 : 0;
      return {
        text: text,
        confidence: confidence,
        message: text.length === 0 ? '未识别到文字，请尝试更清晰的照片' : '识别完成，请确认结果'
      };
    } catch (error) {
      const e: BusinessError = error as BusinessError;
      return { text: '', confidence: 0, message: `识别失败: ${e.code} ${e.message}` };
    } finally {
      await textRecognition.release();
    }
  }

  release(): void {
    // 端侧 OCR 为无状态静态接口，识别结束即释放；保留此方法以兼容页面生命周期调用。
  }
}
